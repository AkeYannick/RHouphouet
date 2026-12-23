import { Controller, Get, Param, Post, Query } from '@nestjs/common';
import { SaspayService } from './saspay.service';

/** Routes d'administration SasPay (protégées par le guard administrateur global). */
@Controller('saspay')
export class SaspayController {
  constructor(private readonly service: SaspayService) {}

  @Get('statut')
  statut() {
    return this.service.verifierConfiguration();
  }

  @Get('transactions')
  transactions(
    @Query('statut') statut?: string,
    @Query('locataireId') locataireId?: string,
  ) {
    return this.service.lister({ statut: statut?.trim() || undefined, locataireId: locataireId?.trim() || undefined });
  }

  @Post('transactions/:id/verifier')
  verifier(@Param('id') id: string) {
    return this.service.verifierAdmin(id);
  }
}
