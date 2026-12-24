import {
  ConflictException,
  Injectable,
  NotFoundException,
  OnModuleDestroy,
  OnModuleInit,
  UnauthorizedException,
} from '@nestjs/common';
import { randomBytes, scryptSync, timingSafeEqual } from 'node:crypto';
import { PrismaService } from '../../prisma/prisma.service';

const DUREE_SESSION = 7 * 24 * 60 * 60 * 1000; // validité d'une session : 7 jours
const INTERVALLE_NETTOYAGE = 10 * 60 * 1000; // purge des sessions expirées

const SCRYPT_N = 16384;
const SCRYPT_R = 8;
const SCRYPT_P = 1;
const LONGUEUR_CLE = 64;

interface SessionLocataire {
  locataireId: string;
  expireLe: number;
}

/** Uniformise les numéros : « 07 08 09 10 11 » et « +225 07 08 09 10 11 » deviennent identiques */
export function normaliserTelephone(valeur: string): string {
  const digits = valeur.replace(/\D/g, '');

  // Numéro ivoirien à 10 chiffres sans indicatif
  if (digits.length === 10) {
    return `+225${digits}`;
  }

  // Déjà avec indicatif (225...) ou autre format international
  return `+${digits}`;
}

/** Hache un mot de passe avec scrypt et un sel aléatoire : `scrypt$N$r$p$sel$hash`. */
export function hacherMotDePasse(motDePasse: string): string {
  const sel = randomBytes(16).toString('hex');
  const hash = scryptSync(motDePasse, sel, LONGUEUR_CLE, {
    N: SCRYPT_N,
    r: SCRYPT_R,
    p: SCRYPT_P,
  }).toString('hex');

  return `scrypt$${SCRYPT_N}$${SCRYPT_R}$${SCRYPT_P}$${sel}$${hash}`;
}

function verifierMotDePasse(motDePasse: string, stocke: string): boolean {
  const [algorithme, n, r, p, sel, hash] = stocke.split('$');

  if (algorithme !== 'scrypt' || !n || !r || !p || !sel || !hash) {
    return false;
  }

  try {
    const attendu = Buffer.from(hash, 'hex');
    const calcule = scryptSync(motDePasse, sel, attendu.length, {
      N: Number(n),
      r: Number(r),
      p: Number(p),
    });

    return attendu.length === calcule.length && timingSafeEqual(attendu, calcule);
  } catch {
    return false;
  }
}

@Injectable()
export class LocataireSessionsService implements OnModuleInit, OnModuleDestroy {
  private readonly sessions = new Map<string, SessionLocataire>();
  private nettoyage?: NodeJS.Timeout;

  constructor(private readonly prisma: PrismaService) {}

  onModuleInit() {
    this.nettoyage = setInterval(() => this.purger(), INTERVALLE_NETTOYAGE);
    this.nettoyage.unref(); // n'empêche pas l'arrêt du processus
  }

  onModuleDestroy() {
    if (this.nettoyage) clearInterval(this.nettoyage);
  }

  /** Supprime les sessions expirées pour ne pas saturer la mémoire */
  private purger() {
    const maintenant = Date.now();

    for (const [jeton, session] of this.sessions) {
      if (session.expireLe <= maintenant) this.sessions.delete(jeton);
    }
  }

  /**
   * Cherche un locataire actif par numéro.
   * TODO performance : ajouter un champ indexé `telephoneNormalise` dans Prisma
   * et remplacer ce parcours par un `findFirst({ where: { telephoneNormalise } })`.
   */
  async trouverLocataire(telephone: string, avecAppartement = false) {
    const normalise = normaliserTelephone(telephone);
    const locataires = await this.prisma.locataire.findMany({
      where: { actif: true },
      ...(avecAppartement ? { include: { appartement: true } } : {}),
    });

    return (
      locataires.find((locataire) => normaliserTelephone(locataire.telephone) === normalise) ??
      null
    );
  }

  /** Vérifie que le numéro est associé à un logement et indique si un mot de passe existe déjà. */
  async verifierTelephone(telephone: string) {
    const locataire = await this.trouverLocataire(telephone);

    if (!locataire) {
      throw new NotFoundException(
        "Ce numéro n'est associé à aucun logement. Contactez votre bailleur.",
      );
    }

    return {
      existe: true,
      motDePasseDefini: Boolean(locataire.motDePasseHash),
    };
  }

  /** Première connexion : définit le mot de passe du locataire puis ouvre sa session. */
  async inscrire(telephone: string, motDePasse: string) {
    const locataire = await this.trouverLocataire(telephone);

    if (!locataire) {
      throw new NotFoundException(
        "Ce numéro n'est associé à aucun logement. Contactez votre bailleur.",
      );
    }

    if (locataire.motDePasseHash) {
      throw new ConflictException(
        'Un mot de passe est déjà défini pour ce numéro. Connectez-vous.',
      );
    }

    const resultat = await this.prisma.locataire.updateMany({
      where: { id: locataire.id, motDePasseHash: null },
      data: { motDePasseHash: hacherMotDePasse(motDePasse) },
    });

    if (resultat.count === 0) {
      throw new ConflictException(
        'Un mot de passe est déjà défini pour ce numéro. Connectez-vous.',
      );
    }

    const complet = await this.prisma.locataire.findUniqueOrThrow({
      where: { id: locataire.id },
      include: { appartement: true },
    });

    return this.ouvrirSession(complet);
  }

  /** Connexion par numéro et mot de passe. */
  async connecter(telephone: string, motDePasse: string) {
    const locataire = await this.trouverLocataire(telephone, true);

    if (
      !locataire ||
      !locataire.motDePasseHash ||
      !verifierMotDePasse(motDePasse, locataire.motDePasseHash)
    ) {
      throw new UnauthorizedException('Numéro ou mot de passe incorrect.');
    }

    return this.ouvrirSession(locataire);
  }

  private ouvrirSession<T extends { id: string }>(locataire: T) {
    const jeton = randomBytes(32).toString('hex');
    const expireLe = Date.now() + DUREE_SESSION;
    this.sessions.set(jeton, { locataireId: locataire.id, expireLe });

    return {
      jeton,
      expireLe: new Date(expireLe).toISOString(),
      locataire,
    };
  }

  verifierJeton(jeton: string): SessionLocataire | null {
    const session = this.sessions.get(jeton);

    if (!session) {
      return null;
    }

    if (session.expireLe <= Date.now()) {
      this.sessions.delete(jeton);
      return null;
    }

    return session;
  }

  deconnecter(jeton: string) {
    this.sessions.delete(jeton);
    return { message: 'Déconnexion effectuée.' };
  }
}
