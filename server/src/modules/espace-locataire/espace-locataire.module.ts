import { Module } from '@nestjs/common';
import { ContratsModule } from '../contrats/contrats.module';
import { MessagesModule } from '../messages/messages.module';
import { PaiementsModule } from '../paiements/paiements.module';
import { SaspayModule } from '../saspay/saspay.module';
import { EspaceLocataireController } from './espace-locataire.controller';
import { EspaceSaspayController } from './espace-saspay.controller';
import { EspaceLocataireService } from './espace-locataire.service';
import { LocataireGuard } from './locataire.guard';
import { LocataireSessionsService } from './locataire-sessions.service';

@Module({
  imports: [PaiementsModule, ContratsModule, MessagesModule, SaspayModule],
  controllers: [EspaceLocataireController, EspaceSaspayController],
  providers: [EspaceLocataireService, LocataireSessionsService, LocataireGuard],
})
export class EspaceLocataireModule {}
