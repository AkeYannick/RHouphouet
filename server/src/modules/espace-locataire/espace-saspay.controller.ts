import {
  Body,
  Controller,
  Get,
  Param,
  Post,
  Req,
  UseGuards,
} from '@nestjs/common';
import { Public } from '../../common/decorators/public.decorator';
import { LocataireGuard } from './locataire.guard';
import {
  ConfirmerOtpSaspayDto,
  InitierPaiementSaspayDto,
  RelancerPaiementSaspayDto,
} from '../saspay/dto/saspay.dto';
import { SaspayService } from '../saspay/saspay.service';

interface RequeteLocataire {
  locataire?: { locataireId: string; expireLe: number };
}

function identifiant(requete: RequeteLocataire): string {
  return requete.locataire?.locataireId ?? '';
}

/** Paiement en ligne SasPay pour le locataire connecté. */
@Public()
@Controller('espace-locataire/saspay')
@UseGuards(LocataireGuard)
export class EspaceSaspayController {
  constructor(private readonly service: SaspayService) {}

  @Get('moyens')
  moyens() {
    return this.service.moyens();
  }

  @Post('paiements')
  initier(@Req() requete: RequeteLocataire, @Body() donnees: InitierPaiementSaspayDto) {
    return this.service.initier(identifiant(requete), donnees);
  }

  @Get('paiements/:id')
  statut(@Req() requete: RequeteLocataire, @Param('id') id: string) {
    return this.service.statut(identifiant(requete), id);
  }

  @Post('paiements/:id/confirmer-otp')
  confirmerOtp(
    @Req() requete: RequeteLocataire,
    @Param('id') id: string,
    @Body() donnees: ConfirmerOtpSaspayDto,
  ) {
    return this.service.confirmerOtp(identifiant(requete), id, donnees);
  }

  @Post('paiements/:id/relancer')
  relancer(
    @Req() requete: RequeteLocataire,
    @Param('id') id: string,
    @Body() donnees: RelancerPaiementSaspayDto,
  ) {
    return this.service.relancer(identifiant(requete), id, donnees);
  }

  @Post('paiements/:id/annuler')
  annuler(@Req() requete: RequeteLocataire, @Param('id') id: string) {
    return this.service.annuler(identifiant(requete), id);
  }
}
