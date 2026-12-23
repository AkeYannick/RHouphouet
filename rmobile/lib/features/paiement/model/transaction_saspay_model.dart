import 'package:rmobile/core/utils/format.dart';

/// Transaction de paiement en ligne SasPay, telle que suivie par le serveur.
class TransactionSaspayModel {
  final String id;
  final String loyerId;
  final int montant;
  final String devise;
  final String pays;
  final String? reseau;
  final String flux;
  final String statut;
  final String? urlPaiement;
  final String? montantDebite;
  final String? montantNet;
  final String? reference;
  final String? erreur;
  final String? paiementId;
  final DateTime? livreLe;
  final DateTime? creeLe;

  const TransactionSaspayModel({
    required this.id,
    required this.loyerId,
    required this.montant,
    required this.devise,
    required this.pays,
    required this.reseau,
    required this.flux,
    required this.statut,
    required this.urlPaiement,
    required this.montantDebite,
    required this.montantNet,
    required this.reference,
    required this.erreur,
    required this.paiementId,
    required this.livreLe,
    required this.creeLe,
  });

  factory TransactionSaspayModel.fromJson(Map<String, dynamic> json) {
    return TransactionSaspayModel(
      id: json['id']?.toString() ?? '',
      loyerId: json['loyerId']?.toString() ?? '',
      montant: entierDepuisJson(json['montant']),
      devise: json['devise']?.toString() ?? 'XOF',
      pays: json['pays']?.toString() ?? '',
      reseau: _texteOptionnel(json['reseau']),
      flux: json['flux']?.toString() ?? 'SOFTPAY',
      statut: json['statut']?.toString() ?? 'EN_ATTENTE',
      urlPaiement: _texteOptionnel(json['urlPaiement']),
      montantDebite: _texteOptionnel(json['montantDebite']),
      montantNet: _texteOptionnel(json['montantNet']),
      reference: _texteOptionnel(json['reference']),
      erreur: _texteOptionnel(json['erreur']),
      paiementId: _texteOptionnel(json['paiementId']),
      livreLe: dateDepuisJson(json['livreLe']),
      creeLe: dateDepuisJson(json['creeLe']),
    );
  }

  bool get estReussi => statut == 'SUCCESS';
  bool get estEnAttente => statut == 'EN_ATTENTE';
  bool get estEchec => statut == 'ECHEC';
  bool get estAnnule => statut == 'ANNULE';
  bool get estSoftpay => flux == 'SOFTPAY';
  bool get aPagePaiement =>
      urlPaiement != null && urlPaiement!.startsWith('http');
}

String? _texteOptionnel(dynamic valeur) {
  if (valeur == null) {
    return null;
  }
  final texte = valeur.toString().trim();
  return texte.isEmpty ? null : texte;
}
