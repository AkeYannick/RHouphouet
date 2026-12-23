import {
  BadGatewayException,
  BadRequestException,
  HttpException,
  Injectable,
  Logger,
  NotFoundException,
  ServiceUnavailableException,
  UnauthorizedException,
} from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { createHmac, randomUUID, timingSafeEqual } from 'node:crypto';
import type { Prisma, TransactionSaspay } from '../../generated/prisma/client';
import type { FluxSaspay, StatutSaspay } from '../../generated/prisma/enums';
import { calculerStatutLoyer } from '../../common/utils/statuts-loyer';
import { libelleMois } from '../../common/utils/dates';
import { PrismaService } from '../../prisma/prisma.service';
import {
  ConfirmerOtpSaspayDto,
  InitierPaiementSaspayDto,
  RelancerPaiementSaspayDto,
} from './dto/saspay.dto';
import {
  SaspayClient,
  type TarifPayinReseau,
  type TransactionSaspayDistante,
} from './saspay.client';

export const STATUTS_SASPAY: StatutSaspay[] = ['EN_ATTENTE', 'SUCCESS', 'ECHEC', 'ANNULE'];

const DUREE_CACHE_TARIFS = 5 * 60 * 1000;
const TOLERANCE_HORODATAGE_WEBHOOK = 300;

export interface MoyenPaiementSaspay {
  paysCode: string;
  paysNom: string;
  devise: string;
  reseauCode: string;
  reseauNom: string;
  otpRequis: boolean;
  otpInstructions: string | null;
  montantMin: number | null;
  montantMax: number | null;
}

export interface VueTransactionSaspay {
  id: string;
  locataireId: string;
  loyerId: string;
  montant: number;
  devise: string;
  pays: string;
  reseau: string | null;
  flux: FluxSaspay;
  statut: StatutSaspay;
  urlPaiement: string | null;
  montantDebite: string | null;
  montantNet: string | null;
  reference: string | null;
  erreur: string | null;
  paiementId: string | null;
  livreLe: string | null;
  creeLe: string;
  modifieLe: string;
}

const INDICATIFS_PAYS: Record<string, string> = {
  CI: '+225',
  BJ: '+229',
  BF: '+226',
  SN: '+221',
  TG: '+228',
  ML: '+223',
  NE: '+227',
  CM: '+237',
  GA: '+241',
};

function formaterMontant(montant: number): string {
  return `${new Intl.NumberFormat('fr-FR').format(montant)} FCFA`;
}

/** SasPay attend des chaînes décimales ("2500.00"), jamais un flottant. */
function montantDecimal(montant: number): string {
  return `${Math.trunc(montant)}.00`;
}

function normaliserStatut(statut?: string | null): StatutSaspay {
  switch ((statut ?? '').toUpperCase()) {
    case 'SUCCESS':
      return 'SUCCESS';
    case 'FAILED':
      return 'ECHEC';
    case 'CANCELLED':
    case 'EXPIRED':
      return 'ANNULE';
    default:
      return 'EN_ATTENTE';
  }
}

function normaliserTelephone(telephone: string, pays: string): string {
  const nettoye = telephone.replace(/[\s().-]/g, '');

  if (nettoye.startsWith('+')) {
    return nettoye;
  }

  if (nettoye.startsWith('00')) {
    return `+${nettoye.slice(2)}`;
  }

  const indicatif = INDICATIFS_PAYS[pays.toUpperCase()];

  if (!indicatif) {
    return `+${nettoye}`;
  }

  if (nettoye.startsWith('0') && nettoye.length <= 9) {
    return `${indicatif}${nettoye.slice(1)}`;
  }

  if (nettoye.length <= 10) {
    return `${indicatif}${nettoye}`;
  }

  return `+${nettoye}`;
}

function decouperNom(nom: string): { prenom: string; nomFamille: string } {
  const morceaux = nom.trim().split(/\s+/).filter(Boolean);

  if (morceaux.length === 0) {
    return { prenom: 'Locataire', nomFamille: 'Locataire' };
  }

  return {
    prenom: morceaux[0],
    nomFamille: morceaux.slice(1).join(' ') || morceaux[0],
  };
}

function enteteWebhook(
  entetes: Record<string, string | string[] | undefined>,
  nom: string,
): string {
  const valeur = entetes[nom] ?? entetes[nom.toLowerCase()];
  return Array.isArray(valeur) ? (valeur[0] ?? '') : (valeur ?? '');
}

@Injectable()
export class SaspayService {
  private readonly logger = new Logger(SaspayService.name);
  private readonly apiKey: string | undefined;
  private readonly webhookSecret: string | undefined;
  private readonly appUrl: string;
  private readonly pays: string;
  private readonly devise: string;
  private cacheTarifs: { expireLe: number; valeur: TarifPayinReseau[] } | null = null;

  constructor(
    configuration: ConfigService,
    private readonly prisma: PrismaService,
    private readonly client: SaspayClient,
  ) {
    this.apiKey = configuration.get<string>('saspay.apiKey');
    this.webhookSecret = configuration.get<string>('saspay.webhookSecret');
    this.appUrl = configuration.getOrThrow<string>('saspay.appUrl');
    this.pays = configuration.getOrThrow<string>('saspay.pays');
    this.devise = configuration.getOrThrow<string>('saspay.devise');
  }

  private messageLisible(probleme: unknown): string {
    if (probleme instanceof HttpException) {
      const reponse = probleme.getResponse();
      if (typeof reponse === 'string') {
        return reponse;
      }
      if (reponse && typeof reponse === 'object' && 'message' in reponse) {
        const message = (reponse as { message: unknown }).message;
        return Array.isArray(message) ? message.join(' · ') : String(message);
      }
    }

    if (probleme instanceof Error) {
      return probleme.message.slice(0, 300);
    }

    return 'Erreur inconnue';
  }

  statutConfiguration() {
    return {
      configure: Boolean(this.apiKey),
      webhookConfigure: Boolean(this.apiKey && this.webhookSecret),
      mode: this.apiKey ? (this.apiKey.startsWith('sk_live_') ? 'production' : 'test') : null,
      cleAffichee: this.apiKey ? `…${this.apiKey.slice(-4)}` : null,
      urlWebhook: `${this.appUrl}/api/saspay/webhook`,
      pays: this.pays,
      devise: this.devise,
    };
  }

  /** Contrôle la configuration : pays (public) puis tarifs (authentifié). */
  async verifierConfiguration() {
    const statut = this.statutConfiguration();

    if (!statut.configure) {
      return { ...statut, apiJoignable: false, cleValide: false, tarifsDisponibles: 0, erreur: null };
    }

    try {
      await this.client.pays();
    } catch (probleme) {
      return {
        ...statut,
        apiJoignable: false,
        cleValide: false,
        tarifsDisponibles: 0,
        erreur: this.messageLisible(probleme),
      };
    }

    try {
      const tarifs = await this.client.mesTarifs();
      const nombre = Array.isArray(tarifs) ? tarifs.length : 0;
      return { ...statut, apiJoignable: true, cleValide: true, tarifsDisponibles: nombre, erreur: null };
    } catch (probleme) {
      return {
        ...statut,
        apiJoignable: true,
        cleValide: false,
        tarifsDisponibles: 0,
        erreur: this.messageLisible(probleme),
      };
    }
  }

  private async tarifs(): Promise<TarifPayinReseau[]> {
    if (this.cacheTarifs && this.cacheTarifs.expireLe > Date.now()) {
      return this.cacheTarifs.valeur;
    }

    const valeur = await this.client.mesTarifs();
    const liste = Array.isArray(valeur) ? valeur : [];
    this.cacheTarifs = { expireLe: Date.now() + DUREE_CACHE_TARIFS, valeur: liste };
    return liste;
  }

  async moyens(): Promise<MoyenPaiementSaspay[]> {
    if (!this.apiKey) {
      throw new ServiceUnavailableException(
        'Le paiement en ligne n’est pas encore disponible. Contactez votre bailleur.',
      );
    }

    const tarifs = await this.tarifs();

    return tarifs
      .filter(
        (tarif) =>
          (tarif.country_code ?? '').toUpperCase() === this.pays &&
          (tarif.currency ?? this.devise).toUpperCase() === this.devise &&
          tarif.payin?.available === true &&
          Boolean(tarif.network_code),
      )
      .map((tarif) => {
        const tiers = tarif.payin?.tiers ?? [];
        const minimum = tiers
          .map((palier) => Number(palier.min_amount))
          .filter((valeur) => Number.isFinite(valeur));
        const maximum = tiers
          .map((palier) => Number(palier.max_amount))
          .filter((valeur) => Number.isFinite(valeur));

        return {
          paysCode: (tarif.country_code ?? this.pays).toUpperCase(),
          paysNom: tarif.country_name ?? this.pays,
          devise: (tarif.currency ?? this.devise).toUpperCase(),
          reseauCode: tarif.network_code as string,
          reseauNom: tarif.network_name ?? (tarif.network_code as string),
          otpRequis: tarif.payin?.otp_required === true,
          otpInstructions: tarif.payin?.otp_instructions?.trim() || null,
          montantMin: minimum.length > 0 ? Math.min(...minimum) : null,
          montantMax: maximum.length > 0 ? Math.max(...maximum) : null,
        };
      })
      .sort((a, b) => a.reseauNom.localeCompare(b.reseauNom, 'fr'));
  }

  private vue(transaction: TransactionSaspay): VueTransactionSaspay {
    return {
      id: transaction.id,
      locataireId: transaction.locataireId,
      loyerId: transaction.loyerId,
      montant: transaction.montant,
      devise: transaction.devise,
      pays: transaction.pays,
      reseau: transaction.reseau,
      flux: transaction.flux,
      statut: transaction.statut,
      urlPaiement: transaction.urlPaiement,
      montantDebite: transaction.montantDebite,
      montantNet: transaction.montantNet,
      reference: transaction.referenceSaspay,
      erreur: transaction.erreur,
      paiementId: transaction.paiementId,
      livreLe: transaction.livreLe ? transaction.livreLe.toISOString() : null,
      creeLe: transaction.creeLe.toISOString(),
      modifieLe: transaction.modifieLe.toISOString(),
    };
  }

  private async relire(id: string): Promise<TransactionSaspay> {
    const transaction = await this.prisma.transactionSaspay.findUnique({ where: { id } });

    if (!transaction) {
      throw new NotFoundException('Paiement introuvable');
    }

    return transaction;
  }

  private async transactionDuLocataire(locataireId: string, id: string) {
    const transaction = await this.prisma.transactionSaspay.findUnique({ where: { id } });

    if (!transaction || transaction.locataireId !== locataireId) {
      throw new NotFoundException('Paiement introuvable');
    }

    return transaction;
  }

  /** Initie un paiement en ligne pour un loyer du locataire connecté. */
  async initier(locataireId: string, donnees: InitierPaiementSaspayDto) {
    if (!this.apiKey) {
      throw new ServiceUnavailableException(
        'Le paiement en ligne n’est pas encore disponible. Contactez votre bailleur.',
      );
    }

    const locataire = await this.prisma.locataire.findUnique({ where: { id: locataireId } });

    if (!locataire || !locataire.actif) {
      throw new NotFoundException('Locataire introuvable ou inactif');
    }

    const loyer = await this.prisma.loyer.findUnique({ where: { id: donnees.loyerId } });

    if (!loyer || loyer.locataireId !== locataireId) {
      throw new NotFoundException('Loyer introuvable');
    }

    if (loyer.statut === 'PAYE') {
      throw new BadRequestException('Ce loyer est déjà entièrement payé');
    }

    const reste = Math.max(loyer.montantDu - loyer.montantRecu, 0);

    if (reste <= 0) {
      throw new BadRequestException('Ce loyer est déjà entièrement payé');
    }

    const montant = donnees.montant ?? reste;

    if (!Number.isInteger(montant) || montant < 1 || montant > reste) {
      throw new BadRequestException(
        `Le montant doit être compris entre 1 et ${formaterMontant(reste)}`,
      );
    }

    const flux: FluxSaspay = donnees.flux ?? (donnees.reseau?.trim() ? 'SOFTPAY' : 'CHECKOUT');

    if (flux === 'SOFTPAY' && !donnees.reseau?.trim()) {
      throw new BadRequestException('Choisissez un réseau de paiement mobile money');
    }

    const transaction = await this.prisma.transactionSaspay.create({
      data: {
        locataireId,
        loyerId: loyer.id,
        montant,
        devise: this.devise,
        pays: this.pays,
        reseau: flux === 'SOFTPAY' ? donnees.reseau!.trim() : null,
        flux,
        statut: 'EN_ATTENTE',
        cleIdempotence: randomUUID(),
      },
    });

    const email = locataire.email?.trim() || `locataire-${locataire.id}@rhouphouet.app`;
    const telephone = normaliserTelephone(locataire.telephone, this.pays);
    const { prenom, nomFamille } = decouperNom(locataire.nom);
    const description = `Loyer ${libelleMois(loyer.mois)} - ${locataire.nom}`;
    const metadata = {
      transactionId: transaction.id,
      locataireId,
      loyerId: loyer.id,
      mois: loyer.mois,
    };

    try {
      if (flux === 'SOFTPAY') {
        const reponse = await this.client.initierSoftpay(
          {
            amount: montantDecimal(montant),
            currency: this.devise,
            country: this.pays,
            network: donnees.reseau!.trim(),
            description,
            // Le payeur supporte les frais : le bailleur reçoit le montant demandé
            fee_charge_mode: 'ADD_ON',
            customer: {
              email,
              first_name: prenom,
              last_name: nomFamille,
              phone: telephone,
            },
            metadata,
            ...(donnees.otp ? { otp: donnees.otp } : {}),
          },
          transaction.cleIdempotence,
        );

        const misAJour = await this.prisma.transactionSaspay.update({
          where: { id: transaction.id },
          data: {
            saspayPaymentId: reponse.id,
            urlPaiement: reponse.checkout_url?.trim() || null,
            statut: normaliserStatut(reponse.status),
          },
        });

        return this.vue(misAJour);
      }

      const session = await this.client.creerSessionCheckout({
        amount: montantDecimal(montant),
        currency: this.devise,
        country: this.pays,
        customer_email: email,
        customer_name: locataire.nom,
        customer_phone: telephone,
        description,
        return_url: `${this.appUrl}/api/saspay/retour?transaction=${transaction.id}`,
        fee_charge_mode: 'ADD_ON',
        metadata,
      });

      const misAJour = await this.prisma.transactionSaspay.update({
        where: { id: transaction.id },
        data: {
          saspaySessionId: session.id,
          urlPaiement: session.checkout_url?.trim() || null,
          statut: normaliserStatut(session.status),
        },
      });

      return this.vue(misAJour);
    } catch (probleme) {
      await this.prisma.transactionSaspay
        .updateMany({
          where: { id: transaction.id, statut: { not: 'SUCCESS' } },
          data: { statut: 'ECHEC', erreur: this.messageLisible(probleme) },
        })
        .catch(() => undefined);

      throw probleme;
    }
  }

  /** Statut d'un paiement du locataire, resynchronisé auprès de SasPay. */
  async statut(locataireId: string, id: string) {
    const transaction = await this.transactionDuLocataire(locataireId, id);
    return this.rafraichir(transaction);
  }

  async verifierAdmin(id: string) {
    return this.rafraichir(await this.relire(id));
  }

  private estErreurPassagere(probleme: unknown): boolean {
    if (probleme instanceof ServiceUnavailableException || probleme instanceof BadGatewayException) {
      return true;
    }

    return probleme instanceof HttpException && probleme.getStatus() === 429;
  }

  /** Interroge SasPay pour obtenir le statut réel et livrer le paiement si SUCCESS. */
  private async rafraichir(transaction: TransactionSaspay): Promise<VueTransactionSaspay> {
    if (transaction.statut === 'SUCCESS') {
      return this.vue(transaction);
    }

    try {
      if (transaction.flux === 'SOFTPAY') {
        if (!transaction.saspayPaymentId) {
          return this.vue(transaction);
        }

        const verification = await this.client.verifierPaiement(transaction.saspayPaymentId);
        return await this.appliquerVerification(transaction, verification);
      }

      if (!transaction.saspaySessionId) {
        return this.vue(transaction);
      }

      const session = await this.client.statutSessionCheckout(transaction.saspaySessionId);

      if (session.transaction_id) {
        const verification = await this.client.verifierPaiement(session.transaction_id);
        let aJour = transaction;

        if (transaction.saspayPaymentId !== session.transaction_id) {
          aJour = await this.prisma.transactionSaspay.update({
            where: { id: transaction.id },
            data: { saspayPaymentId: session.transaction_id },
          });
        }

        return await this.appliquerVerification(aJour, verification);
      }

      const statutSession = (session.status ?? '').toUpperCase();

      if (['CANCELLED', 'EXPIRED', 'FAILED'].includes(statutSession)) {
        await this.prisma.transactionSaspay.updateMany({
          where: { id: transaction.id, statut: { not: 'SUCCESS' } },
          data: { statut: 'ANNULE', erreur: 'Session de paiement annulée ou expirée.' },
        });
      }

      return this.vue(await this.relire(transaction.id));
    } catch (probleme) {
      if (this.estErreurPassagere(probleme)) {
        this.logger.warn(
          `SasPay injoignable pour ${transaction.id} : ${this.messageLisible(probleme)}`,
        );
        return this.vue(transaction);
      }

      throw probleme;
    }
  }

  /** Applique le résultat d'une vérification : seule SUCCESS autorise la livraison. */
  private async appliquerVerification(
    transaction: TransactionSaspay,
    verification: TransactionSaspayDistante,
  ): Promise<VueTransactionSaspay> {
    const statut = (verification.status ?? '').toUpperCase();

    if (statut === 'SUCCESS') {
      return this.livrer(transaction, verification);
    }

    const statutLocal: StatutSaspay =
      statut === 'FAILED' ? 'ECHEC' : statut === 'CANCELLED' ? 'ANNULE' : 'EN_ATTENTE';

    await this.prisma.transactionSaspay.updateMany({
      where: { id: transaction.id, statut: { not: 'SUCCESS' } },
      data: {
        statut: statutLocal,
        montantDebite: verification.debited_amount ?? undefined,
        montantNet: verification.net_amount ?? undefined,
        referenceSaspay: verification.reference ?? undefined,
        erreur:
          statutLocal === 'ECHEC'
            ? 'Le paiement a été refusé ou a échoué.'
            : statutLocal === 'ANNULE'
              ? 'Paiement annulé.'
              : null,
      },
    });

    return this.vue(await this.relire(transaction.id));
  }

  /**
   * Livraison idempotente : la transaction est marquée SUCCESS de façon conditionnelle
   * dans la même transaction SQL que la création du paiement et la mise à jour du loyer.
   */
  private async livrer(
    transaction: TransactionSaspay,
    verification: TransactionSaspayDistante,
  ): Promise<VueTransactionSaspay> {
    await this.prisma.$transaction(async (tx) => {
      const maintenant = new Date();
      const reserve = await tx.transactionSaspay.updateMany({
        where: { id: transaction.id, statut: { not: 'SUCCESS' } },
        data: {
          statut: 'SUCCESS',
          livreLe: maintenant,
          erreur: null,
          montantDebite: verification.debited_amount ?? null,
          montantNet: verification.net_amount ?? null,
          referenceSaspay: verification.reference ?? null,
        },
      });

      if (reserve.count === 0) {
        return;
      }

      const loyer = await tx.loyer.findUnique({
        where: { id: transaction.loyerId },
        include: { locataire: true },
      });

      if (!loyer) {
        return;
      }

      const reste = Math.max(loyer.montantDu - loyer.montantRecu, 0);
      const montantCredite = Math.min(transaction.montant, reste);

      if (montantCredite <= 0) {
        await tx.notification.create({
          data: {
            titre: 'Paiement en ligne reçu (loyer déjà soldé)',
            contenu: `${loyer.locataire.nom} a payé ${formaterMontant(
              transaction.montant,
            )} via SasPay alors que le loyer de ${libelleMois(
              loyer.mois,
            )} était déjà soldé. Un trop-perçu est à régulariser.`,
            type: 'PAIEMENT',
            destinataire: 'ADMIN',
            locataireId: loyer.locataireId,
            lien: '/Paiements',
          },
        });
        return;
      }

      const montantRecu = loyer.montantRecu + montantCredite;
      const statutLoyer = calculerStatutLoyer(loyer.montantDu, montantRecu, loyer.dateEcheance);

      await tx.loyer.update({
        where: { id: loyer.id },
        data: {
          montantRecu,
          statut: statutLoyer,
          datePaiement: maintenant,
          modePaiement: 'MOBILE_MONEY',
        },
      });

      const paiement = await tx.paiement.create({
        data: {
          locataireId: transaction.locataireId,
          loyerId: loyer.id,
          montant: montantCredite,
          modePaiement: 'MOBILE_MONEY',
          datePaiement: maintenant,
          reference: `SAS-${transaction.saspayPaymentId ?? transaction.id}`,
          note: `Paiement en ligne SasPay${
            verification.reference ? ` (${verification.reference})` : ''
          }`,
        },
      });

      await tx.transactionSaspay.update({
        where: { id: transaction.id },
        data: { paiementId: paiement.id },
      });

      await tx.notification.create({
        data: {
          titre: 'Paiement en ligne reçu',
          contenu: `${loyer.locataire.nom} a payé ${formaterMontant(
            montantCredite,
          )} par SasPay pour ${libelleMois(loyer.mois)}.`,
          type: 'PAIEMENT',
          destinataire: 'ADMIN',
          locataireId: loyer.locataireId,
          lien: '/Paiements',
        },
      });

      await tx.notification.create({
        data: {
          titre: 'Paiement enregistré',
          contenu: `Votre paiement en ligne de ${formaterMontant(
            montantCredite,
          )} a bien été reçu. Reste à payer : ${formaterMontant(
            Math.max(loyer.montantDu - montantRecu, 0),
          )}.`,
          type: 'PAIEMENT',
          destinataire: 'LOCATAIRE',
          locataireId: loyer.locataireId,
          lien: '/Loyers',
        },
      });
    });

    return this.vue(await this.relire(transaction.id));
  }

  async confirmerOtp(locataireId: string, id: string, donnees: ConfirmerOtpSaspayDto) {
    const transaction = await this.transactionDuLocataire(locataireId, id);

    if (transaction.statut === 'SUCCESS') {
      return this.vue(transaction);
    }

    if (transaction.flux !== 'SOFTPAY' || !transaction.saspayPaymentId) {
      throw new BadRequestException('Ce paiement n’attend pas de code de confirmation.');
    }

    await this.client.confirmerOtp(transaction.saspayPaymentId, donnees.otp);

    return this.rafraichir(await this.relire(transaction.id));
  }

  async relancer(locataireId: string, id: string, donnees: RelancerPaiementSaspayDto) {
    const transaction = await this.transactionDuLocataire(locataireId, id);

    if (transaction.statut !== 'ECHEC') {
      throw new BadRequestException('Seul un paiement échoué peut être relancé.');
    }

    if (transaction.flux !== 'SOFTPAY' || !transaction.saspayPaymentId) {
      throw new BadRequestException('Ce paiement ne peut pas être relancé.');
    }

    const numero = transaction.nombreRelances + 1;
    const reponse = await this.client.relancerPaiement(
      transaction.saspayPaymentId,
      donnees.methodes?.length ? { methods: donnees.methodes } : {},
      `${transaction.cleIdempotence}-relance-${numero}`,
    );

    await this.prisma.transactionSaspay.update({
      where: { id: transaction.id },
      data: {
        statut: normaliserStatut(reponse.status),
        urlPaiement: reponse.checkout_url?.trim() || transaction.urlPaiement,
        nombreRelances: numero,
        erreur: null,
      },
    });

    return this.rafraichir(await this.relire(transaction.id));
  }

  async annuler(locataireId: string, id: string) {
    const transaction = await this.transactionDuLocataire(locataireId, id);

    if (transaction.statut === 'SUCCESS') {
      return this.vue(transaction);
    }

    if (transaction.flux === 'CHECKOUT' && transaction.saspaySessionId) {
      await this.client.annulerSessionCheckout(transaction.saspaySessionId);
    }

    await this.prisma.transactionSaspay.updateMany({
      where: { id: transaction.id, statut: { not: 'SUCCESS' } },
      data: { statut: 'ANNULE', erreur: 'Paiement annulé par le locataire.' },
    });

    return this.vue(await this.relire(transaction.id));
  }

  async lister(filtres: { statut?: string; locataireId?: string } = {}) {
    const where: Prisma.TransactionSaspayWhereInput = {};

    if (filtres.statut) {
      if (!STATUTS_SASPAY.includes(filtres.statut as StatutSaspay)) {
        throw new BadRequestException('Statut de transaction invalide');
      }
      where.statut = filtres.statut as StatutSaspay;
    }

    if (filtres.locataireId) {
      where.locataireId = filtres.locataireId;
    }

    const transactions = await this.prisma.transactionSaspay.findMany({
      where,
      include: {
        locataire: { include: { appartement: true } },
        loyer: true,
      },
      orderBy: { creeLe: 'desc' },
      take: 200,
    });

    return transactions.map((transaction) => ({
      ...this.vue(transaction),
      locataire: transaction.locataire,
      loyer: {
        id: transaction.loyer.id,
        mois: transaction.loyer.mois,
        montantDu: transaction.loyer.montantDu,
        montantRecu: transaction.loyer.montantRecu,
        statut: transaction.loyer.statut,
      },
    }));
  }

  /** Webhook SasPay : horodatage + signature HMAC sur le corps brut, puis vérification active. */
  async traiterWebhook(
    corpsBrut: Buffer,
    entetes: Record<string, string | string[] | undefined>,
  ) {
    if (!this.webhookSecret) {
      this.logger.warn(
        'Webhook SasPay reçu mais SASPAY_WEBHOOK_SECRET est absent : vérification impossible, événement ignoré.',
      );
      return { recu: true, nonConfigure: true };
    }

    const horodatage = enteteWebhook(entetes, 'x-webhook-timestamp').trim();
    const secondes = Number(horodatage);

    if (!Number.isFinite(secondes) || Math.abs(Date.now() / 1000 - secondes) > TOLERANCE_HORODATAGE_WEBHOOK) {
      throw new UnauthorizedException('Horodatage du webhook invalide.');
    }

    const signatureRecue = enteteWebhook(entetes, 'x-webhook-signature').trim().toLowerCase();
    const signatureAttendue = createHmac('sha256', this.webhookSecret)
      .update(`${horodatage}.`)
      .update(corpsBrut)
      .digest('hex');

    const recue = Buffer.from(signatureRecue, 'utf8');
    const attendue = Buffer.from(signatureAttendue, 'utf8');

    if (recue.length !== attendue.length || !timingSafeEqual(recue, attendue)) {
      throw new UnauthorizedException('Signature du webhook invalide.');
    }

    let charge: { event?: unknown; data?: unknown };

    try {
      charge = JSON.parse(corpsBrut.toString('utf8')) as { event?: unknown; data?: unknown };
    } catch {
      throw new BadRequestException('Corps du webhook invalide.');
    }

    const evenement =
      typeof charge.event === 'string' && charge.event
        ? charge.event
        : enteteWebhook(entetes, 'x-webhook-event').trim();

    if (evenement === 'webhook.test') {
      return { recu: true, test: true };
    }

    const donnees =
      charge.data && typeof charge.data === 'object' && !Array.isArray(charge.data)
        ? (charge.data as Record<string, unknown>)
        : {};
    const paymentId = typeof donnees.id === 'string' ? donnees.id : null;

    if (!paymentId || !evenement.startsWith('transaction.')) {
      return { recu: true, ignore: true };
    }

    const transaction = await this.prisma.transactionSaspay.findUnique({
      where: { saspayPaymentId: paymentId },
    });

    if (!transaction) {
      this.logger.warn(`Webhook ${evenement} pour un paiement SasPay inconnu : ${paymentId}`);
      return { recu: true, ignore: true };
    }

    if (transaction.statut === 'SUCCESS') {
      return { recu: true, dejaTraite: true };
    }

    if (evenement === 'transaction.failed') {
      await this.prisma.transactionSaspay.updateMany({
        where: { id: transaction.id, statut: { not: 'SUCCESS' } },
        data: { statut: 'ECHEC', erreur: 'Le paiement a été refusé ou a échoué.' },
      });
      return { recu: true };
    }

    if (evenement === 'transaction.cancelled') {
      await this.prisma.transactionSaspay.updateMany({
        where: { id: transaction.id, statut: { not: 'SUCCESS' } },
        data: { statut: 'ANNULE', erreur: 'Paiement annulé.' },
      });
      return { recu: true };
    }

    if (evenement === 'transaction.success') {
      // Le webhook déclenche la vérification active : on ne livre jamais sur sa seule foi
      try {
        const verification = await this.client.verifierPaiement(paymentId);
        await this.appliquerVerification(transaction, verification);
      } catch (probleme) {
        this.logger.error(
          `Vérification impossible après webhook ${paymentId} : ${this.messageLisible(probleme)}`,
        );
        throw new ServiceUnavailableException(
          'Vérification du paiement momentanément impossible. Réessayez.',
        );
      }
      return { recu: true };
    }

    return { recu: true, ignore: true };
  }
}
