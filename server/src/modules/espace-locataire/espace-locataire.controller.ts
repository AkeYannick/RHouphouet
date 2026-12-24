import {
  Body,
  Controller,
  Get,
  Headers,
  HttpCode,
  Post,
  Req,
  StreamableFile,
  UseGuards,
} from '@nestjs/common';
import { Throttle } from '@nestjs/throttler';
import { Public } from '../../common/decorators/public.decorator';
import {
  ConnexionLocataireDto,
  InscriptionLocataireDto,
  MessageLocataireDto,
  VerifierTelephoneDto,
} from './dto/espace-locataire.dto';
import { EspacePublic } from './espace-public.decorator';
import { EspaceLocataireService } from './espace-locataire.service';
import { LocataireGuard } from './locataire.guard';
import { LocataireSessionsService } from './locataire-sessions.service';

interface RequeteLocataire {
  locataire?: { locataireId: string; expireLe: number };
}

function identifiant(requete: RequeteLocataire): string {
  return requete.locataire?.locataireId ?? '';
}

/**
 * API consommée par l'application mobile locataire.
 * Le @Public() de classe désactive le guard administrateur global :
 * l'authentification est assurée par LocataireGuard.
 */
@Public()
@Controller('espace-locataire')
@UseGuards(LocataireGuard)
export class EspaceLocataireController {
  constructor(
    private readonly service: EspaceLocataireService,
    private readonly sessions: LocataireSessionsService,
  ) {}

  @EspacePublic()
  @Throttle({ default: { limit: 10, ttl: 60_000 } })
  @Post('verifier-telephone')
  @HttpCode(200)
  verifierTelephone(@Body() donnees: VerifierTelephoneDto) {
    return this.sessions.verifierTelephone(donnees.telephone);
  }

  @EspacePublic()
  @Throttle({ default: { limit: 5, ttl: 60_000 } })
  @Post('inscription')
  @HttpCode(200)
  inscription(@Body() donnees: InscriptionLocataireDto) {
    return this.sessions.inscrire(donnees.telephone, donnees.motDePasse);
  }

  @EspacePublic()
  @Throttle({ default: { limit: 10, ttl: 60_000 } })
  @Post('connexion')
  @HttpCode(200)
  connexion(@Body() donnees: ConnexionLocataireDto) {
    return this.sessions.connecter(donnees.telephone, donnees.motDePasse);
  }

  @EspacePublic()
  @Post('deconnexion')
  @HttpCode(200)
  deconnexion(@Headers('authorization') entete?: string) {
    const [type, jeton] = (entete ?? '').split(' ');
    return this.sessions.deconnecter(type === 'Bearer' && jeton ? jeton : '');
  }

  @Get('moi')
  moi(@Req() requete: RequeteLocataire) {
    return this.service.profil(identifiant(requete));
  }

  @Get('loyers')
  loyers(@Req() requete: RequeteLocataire) {
    return this.service.loyers(identifiant(requete));
  }

  @Get('paiements')
  paiements(@Req() requete: RequeteLocataire) {
    return this.service.listerPaiements(identifiant(requete));
  }

  @Get('contrat')
  contrat(@Req() requete: RequeteLocataire) {
    return this.service.contratActif(identifiant(requete));
  }

  @Get('contrat/pdf')
  async contratPdf(@Req() requete: RequeteLocataire): Promise<StreamableFile> {
    const { contenu, nomFichier } = await this.service.contratActifPdf(
      identifiant(requete),
    );

    return new StreamableFile(contenu, {
      type: 'application/pdf',
      disposition: `attachment; filename="${nomFichier}"`,
      length: contenu.length,
    });
  }

  @Get('messages')
  messages(@Req() requete: RequeteLocataire) {
    return this.service.listerMessages(identifiant(requete));
  }

  @Post('messages')
  envoyerMessage(@Req() requete: RequeteLocataire, @Body() donnees: MessageLocataireDto) {
    return this.service.envoyerMessage(identifiant(requete), donnees);
  }
}
