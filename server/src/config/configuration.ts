/**
 * Configuration typée de l'application.
 * Seul cet endroit lit process.env : le reste du code passe par ConfigService.
 */
export interface ConfigurationApplication {
  port: number;
  clientUrl: string;
  exposeOtp: boolean;
  databaseUrl: string | undefined;
  admin: {
    email: string | undefined;
    motDePasse: string | undefined;
  };
  bailleur: {
    nom: string;
    adresse: string;
    telephone: string;
    email: string;
  };
  lieuSignature: string;
  saspay: {
    apiKey: string | undefined;
    webhookSecret: string | undefined;
    appUrl: string;
    baseUrl: string;
    pays: string;
    devise: string;
  };
}

const URL_SASPAY_LIVE = 'https://api.saspay.me/api/v1';
const URL_SASPAY_SANDBOX = 'https://sandbox-api.saspay.me/api/v1';

function urlBaseSaspay(cleApi: string | undefined): string {
  const explicite = process.env.SASPAY_BASE_URL?.trim();

  if (explicite) {
    return explicite.replace(/\/+$/, '');
  }

  return cleApi?.startsWith('sk_live_') ? URL_SASPAY_LIVE : URL_SASPAY_SANDBOX;
}

export default (): ConfigurationApplication => {
  const cleApiSaspay = process.env.SASPAY_API_KEY?.trim() || undefined;

  return {
    port: Number(process.env.PORT ?? 5000),
    clientUrl: process.env.CLIENT_URL ?? 'http://localhost:5173',
    exposeOtp: process.env.EXPOSE_OTP !== 'false',
    databaseUrl: process.env.DATABASE_URL,
    admin: {
      email: process.env.ADMIN_EMAIL,
      motDePasse: process.env.ADMIN_MOT_DE_PASSE,
    },
    bailleur: {
      nom:
        process.env.BAILLEUR_NOM ??
        'Monsieur HOUPHOUET Kouadio Hénoch Tiburce Eric',
      adresse: process.env.BAILLEUR_ADRESSE ?? 'Abidjan, Côte d’Ivoire',
      telephone: process.env.BAILLEUR_TELEPHONE ?? '',
      email: process.env.BAILLEUR_EMAIL ?? '',
    },
    lieuSignature: process.env.LIEU_SIGNATURE ?? 'Abidjan',
    saspay: {
      apiKey: cleApiSaspay,
      webhookSecret: process.env.SASPAY_WEBHOOK_SECRET?.trim() || undefined,
      appUrl: (process.env.APP_URL ?? `http://localhost:${process.env.PORT ?? 5000}`)
        .trim()
        .replace(/\/+$/, ''),
      baseUrl: urlBaseSaspay(cleApiSaspay),
      pays: (process.env.SASPAY_PAYS ?? 'CI').trim().toUpperCase(),
      devise: (process.env.SASPAY_DEVISE ?? 'XOF').trim().toUpperCase(),
    },
  };
};
