import {
  IsNotEmpty,
  IsString,
  MaxLength,
  MinLength,
} from 'class-validator';

export class VerifierTelephoneDto {
  @IsString({ message: 'Le numéro de téléphone est obligatoire' })
  @IsNotEmpty({ message: 'Le numéro de téléphone est obligatoire' })
  @MaxLength(30, { message: 'Le numéro de téléphone est invalide' })
  telephone!: string;
}

export class InscriptionLocataireDto extends VerifierTelephoneDto {
  @IsString({ message: 'Le mot de passe est obligatoire' })
  @MinLength(8, { message: 'Le mot de passe doit contenir au moins 8 caractères' })
  @MaxLength(72, { message: 'Le mot de passe ne peut pas dépasser 72 caractères' })
  motDePasse!: string;
}

export class ConnexionLocataireDto extends VerifierTelephoneDto {
  @IsString({ message: 'Le mot de passe est obligatoire' })
  @IsNotEmpty({ message: 'Le mot de passe est obligatoire' })
  @MaxLength(72, { message: 'Le mot de passe ne peut pas dépasser 72 caractères' })
  motDePasse!: string;
}

export class MessageLocataireDto {
  @IsString({ message: 'Le message est obligatoire' })
  @IsNotEmpty({ message: 'Le message ne peut pas être vide' })
  @MaxLength(2000, { message: 'Le message ne peut pas dépasser 2000 caractères' })
  contenu!: string;
}
