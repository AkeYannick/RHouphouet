import {
  ArrayMaxSize,
  IsArray,
  IsIn,
  IsInt,
  IsNotEmpty,
  IsOptional,
  IsString,
  Matches,
  MaxLength,
  Min,
} from 'class-validator';

export const FLUX_SASPAY = ['SOFTPAY', 'CHECKOUT'] as const;
export type FluxSaspayDto = (typeof FLUX_SASPAY)[number];

export class InitierPaiementSaspayDto {
  @IsString({ message: 'Le loyer est obligatoire' })
  @IsNotEmpty({ message: 'Le loyer est obligatoire' })
  @MaxLength(40, { message: "L'identifiant du loyer est invalide" })
  loyerId!: string;

  @IsOptional()
  @IsInt({ message: 'Le montant doit être un nombre entier' })
  @Min(1, { message: 'Le montant doit être supérieur à zéro' })
  montant?: number;

  @IsOptional()
  @IsIn([...FLUX_SASPAY], { message: 'Flux de paiement invalide' })
  flux?: FluxSaspayDto;

  @IsOptional()
  @IsString({ message: 'Le réseau de paiement est invalide' })
  @MaxLength(40, { message: 'Le réseau de paiement est invalide' })
  reseau?: string;

  @IsOptional()
  @IsString({ message: 'Le code de paiement est invalide' })
  @Matches(/^\d{4,12}$/, {
    message: 'Le code de paiement doit contenir entre 4 et 12 chiffres',
  })
  otp?: string;
}

export class ConfirmerOtpSaspayDto {
  @IsString({ message: 'Le code de confirmation est obligatoire' })
  @Matches(/^\d{4,12}$/, {
    message: 'Le code de confirmation doit contenir entre 4 et 12 chiffres',
  })
  otp!: string;
}

export class RelancerPaiementSaspayDto {
  @IsOptional()
  @IsArray({ message: 'La liste des réseaux est invalide' })
  @ArrayMaxSize(5, { message: 'Cinq réseaux au maximum' })
  @IsString({ each: true, message: 'Chaque réseau doit être une chaîne' })
  @MaxLength(40, { each: true, message: 'Code réseau trop long' })
  methodes?: string[];
}
