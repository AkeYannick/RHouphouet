int? _entierOptionnel(dynamic valeur) {
  if (valeur is num) {
    return valeur.toInt();
  }
  if (valeur is String) {
    return num.tryParse(valeur)?.toInt();
  }
  return null;
}

/// Réseau de paiement mobile money disponible pour le pays du bailleur.
class MoyenPaiementSaspay {
  final String paysCode;
  final String paysNom;
  final String devise;
  final String reseauCode;
  final String reseauNom;
  final bool otpRequis;
  final String? otpInstructions;
  final int? montantMin;
  final int? montantMax;

  const MoyenPaiementSaspay({
    required this.paysCode,
    required this.paysNom,
    required this.devise,
    required this.reseauCode,
    required this.reseauNom,
    required this.otpRequis,
    required this.otpInstructions,
    required this.montantMin,
    required this.montantMax,
  });

  bool get estCarte {
    final libelle = '$reseauCode $reseauNom'.toLowerCase();
    return libelle.contains('card') ||
        libelle.contains('carte') ||
        libelle.contains('visa') ||
        libelle.contains('master');
  }

  String get categorie => estCarte ? 'Carte bancaire' : 'Mobile Money';

  factory MoyenPaiementSaspay.fromJson(Map<String, dynamic> json) {
    final instructions = json['otpInstructions']?.toString().trim();

    return MoyenPaiementSaspay(
      paysCode: json['paysCode']?.toString() ?? '',
      paysNom: json['paysNom']?.toString() ?? '',
      devise: json['devise']?.toString() ?? 'XOF',
      reseauCode: json['reseauCode']?.toString() ?? '',
      reseauNom:
          json['reseauNom']?.toString() ?? json['reseauCode']?.toString() ?? '',
      otpRequis: json['otpRequis'] == true,
      otpInstructions:
          instructions == null || instructions.isEmpty ? null : instructions,
      montantMin: _entierOptionnel(json['montantMin']),
      montantMax: _entierOptionnel(json['montantMax']),
    );
  }
}
