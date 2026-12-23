import {
  BadRequestException,
  Controller,
  Get,
  Headers,
  HttpCode,
  Post,
  Query,
  RawBodyRequest,
  Req,
} from '@nestjs/common';
import { Throttle } from '@nestjs/throttler';
import type { Request } from 'express';
import { Public } from '../../common/decorators/public.decorator';
import { SaspayService } from './saspay.service';

function pageRetour(transactionId: string | undefined, succes: boolean): string {
  const titre = succes ? 'Retour au paiement' : 'Paiement SasPay';
  const texte = succes
    ? 'Merci ! Dès que SasPay confirme le paiement, votre loyer sera automatiquement mis à jour dans l’application. Vous pouvez maintenant revenir à l’application mobile.'
    : 'Vous pouvez revenir à l’application mobile pour suivre l’état de votre paiement.';
  const reference = transactionId
    ? `<p>Référence de transaction : <strong>${transactionId.replace(/[^a-zA-Z0-9_-]/g, '')}</strong></p>`
    : '';

  return `<!doctype html>
<html lang="fr">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${titre}</title>
<style>
  body { font-family: system-ui, -apple-system, sans-serif; background: #fafafc; color: #1f2937; margin: 0; padding: 32px 16px; }
  main { max-width: 420px; margin: 48px auto; background: #fff; border-radius: 16px; padding: 28px; box-shadow: 0 8px 24px rgba(15, 23, 42, 0.08); text-align: center; }
  h1 { font-size: 20px; margin: 0 0 12px; }
  p { font-size: 14px; line-height: 1.5; color: #4b5563; }
</style>
</head>
<body>
<main>
  <h1>${titre}</h1>
  <p>${texte}</p>
  ${reference}
</main>
</body>
</html>`;
}

/** Webhook SasPay et page de retour du paiement hébergé (routes publiques). */
@Public()
@Controller('saspay')
export class SaspayWebhookController {
  constructor(private readonly service: SaspayService) {}

  @Throttle({ default: { limit: 300, ttl: 60_000 } })
  @Post('webhook')
  @HttpCode(200)
  webhook(
    @Req() requete: RawBodyRequest<Request>,
    @Headers() entetes: Record<string, string | string[] | undefined>,
  ) {
    if (!requete.rawBody || requete.rawBody.length === 0) {
      throw new BadRequestException('Corps du webhook manquant.');
    }

    return this.service.traiterWebhook(requete.rawBody, entetes);
  }

  @Get('retour')
  retour(@Query('transaction') transaction?: string) {
    return pageRetour(transaction, Boolean(transaction));
  }
}
