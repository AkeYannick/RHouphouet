import 'package:rmobile/core/network/api_client.dart';
import 'package:rmobile/core/session/session_store.dart';
import 'package:rmobile/features/accueil/model/loyer_model.dart';
import 'package:rmobile/features/auth/model/user_model.dart';
import 'package:rmobile/features/contrat/model/contrat_model.dart';
import 'package:rmobile/features/historique/model/paiement_model.dart';
import 'package:rmobile/features/messages/model/message_model.dart';
import 'package:rmobile/features/paiement/model/moyen_paiement_saspay_model.dart';
import 'package:rmobile/features/paiement/model/transaction_saspay_model.dart';

/// Point d'entrée unique vers l'API de l'espace locataire.
class EspaceLocataireRepository {
  EspaceLocataireRepository({ApiClient? client})
    : _client = client ?? ApiClient();

  final ApiClient _client;

  static const String _base = '/espace-locataire';
  static const String _baseSaspay = '$_base/saspay';

  /// Vérifie que le numéro est associé à un logement du bailleur.
  /// Renvoie `true` si un mot de passe a déjà été défini pour ce numéro.
  Future<bool> verifierTelephone(String telephone) async {
    final reponse = await _client.post(
      '$_base/verifier-telephone',
      donnees: {'telephone': telephone},
    );

    if (reponse is! Map) {
      throw const ApiException('Réponse inattendue du serveur.');
    }

    return reponse['motDePasseDefini'] == true;
  }

  /// Première connexion : définit le mot de passe et ouvre la session.
  Future<LocataireModel> definirMotDePasse({
    required String telephone,
    required String motDePasse,
  }) async {
    final reponse = await _client.post(
      '$_base/inscription',
      donnees: {'telephone': telephone, 'motDePasse': motDePasse},
    );

    return _enregistrerSession(reponse);
  }

  /// Connexion par numéro de téléphone et mot de passe.
  Future<LocataireModel> connecter({
    required String telephone,
    required String motDePasse,
  }) async {
    final reponse = await _client.post(
      '$_base/connexion',
      donnees: {'telephone': telephone, 'motDePasse': motDePasse},
    );

    return _enregistrerSession(reponse);
  }

  Future<LocataireModel> _enregistrerSession(dynamic reponse) async {
    if (reponse is! Map) {
      throw const ApiException('Réponse inattendue du serveur.');
    }

    final jeton = reponse['jeton']?.toString();
    final locataireJson = reponse['locataire'];

    if (jeton == null || jeton.isEmpty || locataireJson is! Map) {
      throw const ApiException('Réponse inattendue du serveur.');
    }

    final locataire = Map<String, dynamic>.from(locataireJson);
    await SessionStore.enregistrer(jeton: jeton, locataire: locataire);

    return LocataireModel.fromJson(locataire);
  }

  Future<LocataireModel> profil() async {
    final reponse = await _authentifie(() => _client.get('$_base/moi'));

    if (reponse is! Map) {
      throw const ApiException('Profil indisponible.');
    }

    return LocataireModel.fromJson(Map<String, dynamic>.from(reponse));
  }

  Future<List<LoyerModel>> loyers() async {
    final reponse = await _authentifie(() => _client.get('$_base/loyers'));

    if (reponse is! List) {
      return const [];
    }

    return reponse
        .whereType<Map>()
        .map((json) => LoyerModel.fromJson(Map<String, dynamic>.from(json)))
        .toList();
  }

  Future<List<PaiementModel>> paiements() async {
    final reponse = await _authentifie(() => _client.get('$_base/paiements'));

    if (reponse is! List) {
      return const [];
    }

    return reponse
        .whereType<Map>()
        .map((json) => PaiementModel.fromJson(Map<String, dynamic>.from(json)))
        .toList();
  }

  /// Réseaux mobile money disponibles pour le paiement en ligne (SasPay).
  Future<List<MoyenPaiementSaspay>> moyensSaspay() async {
    final reponse = await _authentifie(
      () => _client.get('$_baseSaspay/moyens'),
    );

    if (reponse is! List) {
      return const [];
    }

    return reponse
        .whereType<Map>()
        .map((json) => MoyenPaiementSaspay.fromJson(Map<String, dynamic>.from(json)))
        .toList();
  }

  /// Initie un paiement en ligne pour un loyer. Le serveur vérifie le statut
  /// réel auprès de SasPay : ne jamais considérer le paiement comme réussi
  /// avant un statut `SUCCESS` renvoyé par [statutPaiementSaspay].
  Future<TransactionSaspayModel> initierPaiementSaspay({
    required String loyerId,
    required int montant,
    String? reseau,
    String? flux,
    String? otp,
  }) async {
    final reponse = await _authentifie(
      () => _client.post(
        '$_baseSaspay/paiements',
        donnees: {
          'loyerId': loyerId,
          'montant': montant,
          'reseau': ?reseau,
          'flux': ?flux,
          'otp': ?otp,
        },
      ),
    );

    return _transactionSaspay(reponse);
  }

  /// Statut d'un paiement en ligne, resynchronisé côté serveur avec SasPay.
  Future<TransactionSaspayModel> statutPaiementSaspay(String id) async {
    final reponse = await _authentifie(
      () => _client.get('$_baseSaspay/paiements/$id'),
    );

    return _transactionSaspay(reponse);
  }

  Future<TransactionSaspayModel> confirmerOtpSaspay(
    String id,
    String otp,
  ) async {
    final reponse = await _authentifie(
      () => _client.post(
        '$_baseSaspay/paiements/$id/confirmer-otp',
        donnees: {'otp': otp},
      ),
    );

    return _transactionSaspay(reponse);
  }

  Future<TransactionSaspayModel> relancerPaiementSaspay(String id) async {
    final reponse = await _authentifie(
      () => _client.post(
        '$_baseSaspay/paiements/$id/relancer',
        donnees: const <String, dynamic>{},
      ),
    );

    return _transactionSaspay(reponse);
  }

  Future<TransactionSaspayModel> annulerPaiementSaspay(String id) async {
    final reponse = await _authentifie(
      () => _client.post(
        '$_baseSaspay/paiements/$id/annuler',
        donnees: const <String, dynamic>{},
      ),
    );

    return _transactionSaspay(reponse);
  }

  TransactionSaspayModel _transactionSaspay(dynamic reponse) {
    if (reponse is! Map) {
      throw const ApiException('Réponse inattendue du serveur.');
    }

    return TransactionSaspayModel.fromJson(
      Map<String, dynamic>.from(reponse),
    );
  }

  Future<ContratModel?> contrat() async {
    final reponse = await _authentifie(() => _client.get('$_base/contrat'));

    if (reponse is! Map) {
      return null;
    }

    return ContratModel.fromJson(Map<String, dynamic>.from(reponse));
  }

  /// PDF du contrat actif, généré par le serveur.
  Future<List<int>> telechargerContratPdf() {
    return _authentifie(() => _client.getOctets('$_base/contrat/pdf'));
  }

  Future<List<MessageModel>> messages() async {
    final reponse = await _authentifie(() => _client.get('$_base/messages'));
    final liste = reponse is Map ? reponse['messages'] : reponse;

    if (liste is! List) {
      return const [];
    }

    return liste
        .whereType<Map>()
        .map((json) => MessageModel.fromJson(Map<String, dynamic>.from(json)))
        .toList();
  }

  Future<MessageModel> envoyerMessage(String contenu) async {
    final reponse = await _authentifie(
      () => _client.post('$_base/messages', donnees: {'contenu': contenu}),
    );

    if (reponse is! Map) {
      throw const ApiException('Message envoyé mais réponse inattendue.');
    }

    return MessageModel.fromJson(Map<String, dynamic>.from(reponse));
  }

  Future<void> deconnexion() async {
    try {
      await _client.post('$_base/deconnexion');
    } catch (_) {
      // La session locale est effacée même si le serveur est injoignable.
    } finally {
      await SessionStore.effacer();
    }
  }

  /// Efface la session si le jeton n'est plus valide côté serveur.
  Future<T> _authentifie<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on ApiException catch (erreur) {
      if (erreur.sessionExpiree) {
        await SessionStore.effacer();
      }
      rethrow;
    }
  }
}
