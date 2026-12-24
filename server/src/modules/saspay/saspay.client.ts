import {
  BadGatewayException,
  BadRequestException,
  ConflictException,
  ForbiddenException,
  HttpException,
  Injectable,
  Logger,
  NotFoundException,
  ServiceUnavailableException,
  UnprocessableEntityException,
} from '@nestjs/common';
import { ConfigService } from '@nestjs/config';

export interface ReponseSoftpay {
  id: string;
  status?: string;
  checkout_url?: string;
  message?: string;
}

export interface TransactionSaspayDistante {
  id: string;
  reference?: string;
  status?: string;
  requested_amount?: string;
  debited_amount?: string;
  net_amount?: string;
  client_fee?: string;
  gateway_fee?: string;
  platform_fee?: string;
  currency?: string;
  external_reference?: string;
  description?: string;
}

export interface SessionCheckoutSaspayDistante {
  id: string;
  slug?: string;
  checkout_url?: string;
  status?: string;
}

export interface StatutSessionCheckoutDistante {
  id: string;
  status?: string;
  transaction_id?: string | null;
  transaction_status?: string | null;
}

export interface TarifPayinReseau {
  country_code?: string;
  country_name?: string;
  currency?: string;
  network_code?: string;
  network_name?: string;
  payin?: {
    available?: boolean;
    otp_required?: boolean;
    otp_instructions?: string | null;
    tiers?: { min_amount?: string; max_amount?: string; currency?: string }[];
  } | null;
}

/** La spécification SasPay renvoie soit l'objet direct, soit une enveloppe { success, data, code }. */
function extraireDonnees(donnees: unknown): unknown {
  if (donnees && typeof donnees === 'object' && !Array.isArray(donnees)) {
    const objet = donnees as Record<string, unknown>;

    if ('success' in objet && 'data' in objet) {
      return objet.data;
    }
  }

  return donnees;
}

function messageErreurSaspay(donnees: unknown): string | null {
  if (typeof donnees === 'string') {
    const texte = donnees.trim();
    return texte ? texte.slice(0, 300) : null;
  }

  if (!donnees || typeof donnees !== 'object') {
    return null;
  }

  const objet = donnees as Record<string, unknown>;
  const erreur = objet.error;

  if (erreur && typeof erreur === 'object' && !Array.isArray(erreur)) {
    const message = (erreur as Record<string, unknown>).message;
    if (typeof message === 'string' && message) {
      return message;
    }
  }

  if (typeof objet.message === 'string' && objet.message) {
    return objet.message;
  }

  if (Array.isArray(objet.message)) {
    return objet.message.map(String).join(' · ');
  }

  // Erreurs de validation : { champ: ["message"] }
  const champs = Object.keys(objet).filter(
    (cle) => !['success', 'code', 'statusCode', 'error'].includes(cle),
  );

  if (champs.length > 0 && champs.every((cle) => Array.isArray(objet[cle]))) {
    return champs
      .map((cle) => `${cle} : ${(objet[cle] as unknown[]).join(', ')}`)
      .join(' · ');
  }

  return null;
}

function codeErreurSaspay(donnees: unknown): string | null {
  if (!donnees || typeof donnees !== 'object') {
    return null;
  }

  const objet = donnees as Record<string, unknown>;

  if (typeof objet.code === 'string') {
    return objet.code;
  }

  const erreur = objet.error;

  if (erreur && typeof erreur === 'object' && !Array.isArray(erreur)) {
    const code = (erreur as Record<string, unknown>).code;
    if (typeof code === 'string') {
      return code;
    }
  }

  return null;
}

interface OptionsRequete {
  corps?: unknown;
  cleIdempotence?: string;
  tentatives?: number;
  delaiMs?: number;
}

@Injectable()
export class SaspayClient {
  private readonly logger = new Logger(SaspayClient.name);
  private readonly apiKey: string | undefined;
  private readonly baseUrl: string;

  constructor(configuration: ConfigService) {
    this.apiKey = configuration.get<string>('saspay.apiKey');
    this.baseUrl = configuration.getOrThrow<string>('saspay.baseUrl');
  }

  private async requete<T>(
    methode: 'GET' | 'POST',
    chemin: string,
    options: OptionsRequete = {},
  ): Promise<T> {
    if (!this.apiKey) {
      throw new ServiceUnavailableException(
        'Le paiement en ligne n’est pas encore configuré. Contactez votre bailleur.',
      );
    }

    const tentatives = Math.max(1, options.tentatives ?? 1);

    for (let tentative = 1; tentative <= tentatives; tentative += 1) {
      const entetes = new Headers({
        Authorization: `Bearer ${this.apiKey}`,
        Accept: 'application/json',
      });

      if (options.corps !== undefined) {
        entetes.set('Content-Type', 'application/json');
      }

      if (options.cleIdempotence) {
        entetes.set('Idempotency-Key', options.cleIdempotence);
      }

      let reponse: Response;

      try {
        reponse = await fetch(`${this.baseUrl}${chemin}`, {
          method: methode,
          headers: entetes,
          body: options.corps === undefined ? undefined : JSON.stringify(options.corps),
          signal: AbortSignal.timeout(15_000),
        });
      } catch {
        // Un timeout réseau ne prouve pas l'échec côté SasPay : on réessaie avec la même clé
        if (tentative < tentatives) {
          await new Promise((resolution) => setTimeout(resolution, options.delaiMs ?? 700));
          continue;
        }

        throw new ServiceUnavailableException(
          'Le service de paiement est momentanément indisponible. Réessayez dans un instant.',
        );
      }

      const texte = await reponse.text();
      let donnees: unknown = null;

      if (texte) {
        try {
          donnees = JSON.parse(texte);
        } catch {
          donnees = texte;
        }
      }

      if (!reponse.ok) {
        this.leverErreur(reponse.status, donnees);
      }

      return extraireDonnees(donnees) as T;
    }

    throw new ServiceUnavailableException(
      'Le service de paiement est momentanément indisponible. Réessayez dans un instant.',
    );
  }

  private leverErreur(statut: number, donnees: unknown): never {
    // Le détail renvoyé par SasPay reste dans les journaux serveur ; le client
    // ne reçoit que des messages génériques.
    const message = messageErreurSaspay(donnees);
    const code = codeErreurSaspay(donnees);

    this.logger.warn(
      `Erreur SasPay HTTP ${statut}${code ? ` (${code})` : ''} : ${message ?? 'sans détail'}`,
    );

    switch (statut) {
      case 400:
        throw new BadRequestException(
          'La demande de paiement est invalide. Vérifiez les informations saisies et réessayez.',
        );
      case 401:
        throw new ServiceUnavailableException(
          'Le paiement en ligne n’est pas correctement configuré. Contactez votre bailleur.',
        );
      case 403:
        if (code === 'api_key_scope_forbidden') {
          throw new ServiceUnavailableException(
            'Le paiement en ligne n’est pas correctement configuré. Contactez votre bailleur.',
          );
        }
        throw new ForbiddenException('Opération de paiement non autorisée.');
      case 404:
        throw new NotFoundException('Transaction de paiement introuvable.');
      case 409:
        throw new ConflictException(
          'Un paiement identique est déjà en cours de traitement. Patientez un instant puis vérifiez son statut.',
        );
      case 410:
        throw new BadRequestException('Ce lien de paiement a expiré.');
      case 422:
        if (code === 'prepayment_otp_missing') {
          throw new UnprocessableEntityException(
            'Ce réseau exige un code de paiement à obtenir via le code USSD indiqué avant de payer.',
          );
        }
        throw new UnprocessableEntityException(
          'Le paiement ne peut pas être effectué pour le moment.',
        );
      case 429:
        throw new HttpException(
          'Le service de paiement est momentanément saturé. Réessayez dans quelques instants.',
          429,
        );
      case 503:
        throw new ServiceUnavailableException(
          'Le service de paiement est momentanément indisponible. Réessayez dans un instant.',
        );
      default:
        if (statut >= 500) {
          throw new BadGatewayException(
            'Le service de paiement est momentanément indisponible. Réessayez dans un instant.',
          );
        }
        throw new BadRequestException('La demande de paiement n’a pas pu aboutir.');
    }
  }

  /** Pousse une demande de paiement sur le téléphone du client (Idempotency-Key obligatoire en pratique). */
  initierSoftpay(corps: Record<string, unknown>, cleIdempotence: string) {
    return this.requete<ReponseSoftpay>('POST', '/payments/softpay/', {
      corps,
      cleIdempotence,
      tentatives: 2,
    });
  }

  /** Seule source fiable du statut réel d'un paiement. */
  verifierPaiement(paymentId: string) {
    return this.requete<TransactionSaspayDistante>(
      'GET',
      `/payments/${encodeURIComponent(paymentId)}/verify/`,
    );
  }

  confirmerOtp(paymentId: string, otp: string) {
    return this.requete<{ id?: string; status?: string }>(
      'POST',
      `/payments/${encodeURIComponent(paymentId)}/confirm-otp/`,
      { corps: { otp } },
    );
  }

  relancerPaiement(paymentId: string, corps: Record<string, unknown>, cleIdempotence: string) {
    return this.requete<ReponseSoftpay>('POST', `/payments/${encodeURIComponent(paymentId)}/retry/`, {
      corps,
      cleIdempotence,
      tentatives: 2,
    });
  }

  creerSessionCheckout(corps: Record<string, unknown>) {
    return this.requete<SessionCheckoutSaspayDistante>('POST', '/checkout-sessions/', { corps });
  }

  statutSessionCheckout(id: string) {
    return this.requete<StatutSessionCheckoutDistante>(
      'GET',
      `/checkout-sessions/${encodeURIComponent(id)}/status/`,
    );
  }

  annulerSessionCheckout(id: string) {
    return this.requete<SessionCheckoutSaspayDistante>(
      'POST',
      `/checkout-sessions/${encodeURIComponent(id)}/cancel/`,
      { corps: {} },
    );
  }

  /** Tarifs et disponibilités par réseau pour la clé courante (pays, réseaux, OTP préalable). */
  mesTarifs() {
    return this.requete<TarifPayinReseau[]>('GET', '/pricing/my-rates/');
  }

  /** Endpoint public : sert de contrôle de connectivité à SasPay. */
  pays() {
    return this.requete<unknown[]>('GET', '/countries/');
  }
}
