import 'package:flutter/material.dart';
import 'package:rmobile/core/data/espace_locataire_repository.dart';
import 'package:rmobile/core/network/api_client.dart';
import 'package:rmobile/core/session/signaux_app.dart';
import 'package:rmobile/core/utils/format.dart';
import 'package:rmobile/features/accueil/model/loyer_model.dart';
import 'package:rmobile/features/paiement/model/moyen_paiement_saspay_model.dart';
import 'package:rmobile/features/paiement/model/transaction_saspay_model.dart';

/// Onglet actif de la feuille de paiement.
enum ModePaiementSheet { enLigne, declaration }

/// Résultat d'une étape du paiement en ligne SasPay.
enum ResultatPaiementSaspay { enAttente, reussi, echoue, annule }

/// Formulaire de paiement d'un loyer : paiement en ligne SasPay ou
/// déclaration manuelle d'un versement.
class DeclarationPaiementViewModel extends ChangeNotifier {
  DeclarationPaiementViewModel({
    required LoyerModel loyer,
    EspaceLocataireRepository? repository,
  }) : _loyer = loyer,
       _repository = repository ?? EspaceLocataireRepository() {
    montantController = TextEditingController(text: '${loyer.reste}');
    chargerMoyens();
  }

  final LoyerModel _loyer;
  final EspaceLocataireRepository _repository;

  static const List<String> modes = [
    'MOBILE_MONEY',
    'ESPECES',
    'VIREMENT',
    'CARTE',
  ];

  late final TextEditingController montantController;
  final TextEditingController noteController = TextEditingController();
  final TextEditingController otpController = TextEditingController();
  final TextEditingController otpConfirmationController = TextEditingController();

  String _modePaiement = 'MOBILE_MONEY';
  bool _isLoading = false;
  String? _errorMessage;

  bool _chargementMoyens = true;
  List<MoyenPaiementSaspay> _moyens = const [];
  MoyenPaiementSaspay? _moyenSelectionne;
  ModePaiementSheet _mode = ModePaiementSheet.declaration;
  bool _choixModeManuel = false;
  TransactionSaspayModel? _transaction;
  bool _succesSignale = false;
  bool _suiviAutoEpuise = false;

  LoyerModel get loyer => _loyer;
  String get modePaiement => _modePaiement;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  bool get chargementMoyens => _chargementMoyens;
  List<MoyenPaiementSaspay> get moyens => _moyens;
  MoyenPaiementSaspay? get moyenSelectionne => _moyenSelectionne;
  ModePaiementSheet get mode => _mode;
  TransactionSaspayModel? get transaction => _transaction;
  bool get enLigneDisponible => _moyens.isNotEmpty;
  bool get suiviAutoEpuise => _suiviAutoEpuise;

  /// Charge les réseaux mobile money proposés par SasPay. En cas d'erreur
  /// (service non configuré ou indisponible), seul le mode déclaration reste
  /// accessible.
  Future<void> chargerMoyens() async {
    try {
      final moyens = await _repository.moyensSaspay();
      _moyens = moyens;
      _moyenSelectionne = moyens.isNotEmpty ? moyens.first : null;
      if (moyens.isNotEmpty && !_choixModeManuel) {
        _mode = ModePaiementSheet.enLigne;
      }
    } on ApiException {
      _moyens = const [];
      _moyenSelectionne = null;
    } catch (_) {
      _moyens = const [];
      _moyenSelectionne = null;
    } finally {
      _chargementMoyens = false;
      notifyListeners();
    }
  }

  void changerModeSheet(ModePaiementSheet mode) {
    if (_mode == mode || _isLoading || _transaction != null) return;
    _mode = mode;
    _choixModeManuel = true;
    _errorMessage = null;
    notifyListeners();
  }

  void choisirMoyen(MoyenPaiementSaspay moyen) {
    if (_moyenSelectionne?.reseauCode == moyen.reseauCode) return;
    _moyenSelectionne = moyen;
    _errorMessage = null;
    notifyListeners();
  }

  void changerMode(String mode) {
    if (_modePaiement == mode) return;
    _modePaiement = mode;
    notifyListeners();
  }

  void clearError() {
    if (_errorMessage != null) {
      _errorMessage = null;
      notifyListeners();
    }
  }

  void signalerErreur(String message) {
    _errorMessage = message;
    notifyListeners();
  }

  void marquerSuiviEpuise() {
    if (_suiviAutoEpuise) return;
    _suiviAutoEpuise = true;
    notifyListeners();
  }

  void reinitialiserTransaction() {
    if (_isLoading) return;
    _transaction = null;
    _errorMessage = null;
    _suiviAutoEpuise = false;
    otpConfirmationController.clear();
    notifyListeners();
  }

  int? _lireMontant() {
    final chiffres = montantController.text.replaceAll(RegExp(r'\D'), '');
    return int.tryParse(chiffres);
  }

  String? _validerMontant() {
    final montant = _lireMontant();

    if (montant == null || montant < 1) {
      return 'Saisissez un montant supérieur à 0.';
    }

    if (montant > _loyer.reste) {
      return 'Le montant dépasse le reste à payer (${formaterMontant(_loyer.reste)}).';
    }

    return null;
  }

  ResultatPaiementSaspay _resultatDe(TransactionSaspayModel transaction) {
    if (transaction.estReussi) return ResultatPaiementSaspay.reussi;
    if (transaction.estEnAttente) return ResultatPaiementSaspay.enAttente;
    if (transaction.estAnnule) return ResultatPaiementSaspay.annule;
    return ResultatPaiementSaspay.echoue;
  }

  void _signalerSucces() {
    if (_succesSignale) return;
    _succesSignale = true;
    SignauxApp.paiements.value++;
  }

  /// Initie le paiement en ligne pour le loyer. Le paiement n'est considéré
  /// comme réussi qu'au retour de [ResultatPaiementSaspay.reussi] (statut
  /// `SUCCESS` vérifié par le serveur auprès de SasPay).
  Future<ResultatPaiementSaspay?> payerEnLigne() async {
    if (_isLoading) return null;

    final erreurMontant = _validerMontant();
    if (erreurMontant != null) {
      signalerErreur(erreurMontant);
      return null;
    }
    final montant = _lireMontant()!;

    final moyen = _moyenSelectionne;
    if (moyen != null) {
      if (moyen.montantMin != null && montant < moyen.montantMin!) {
        signalerErreur(
          'Le montant minimum pour ${moyen.reseauNom} est de '
          '${formaterMontant(moyen.montantMin!)}.',
        );
        return null;
      }
      if (moyen.montantMax != null && montant > moyen.montantMax!) {
        signalerErreur(
          'Le montant maximum pour ${moyen.reseauNom} est de '
          '${formaterMontant(moyen.montantMax!)}.',
        );
        return null;
      }
      if (moyen.otpRequis && otpController.text.trim().isEmpty) {
        signalerErreur(
          moyen.otpInstructions ??
              'Saisissez le code OTP exigé par ${moyen.reseauNom}.',
        );
        return null;
      }
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final transaction = await _repository.initierPaiementSaspay(
        loyerId: _loyer.id,
        montant: montant,
        reseau: moyen?.reseauCode,
        flux: moyen != null ? 'SOFTPAY' : null,
        otp: moyen?.otpRequis == true ? otpController.text.trim() : null,
      );

      _transaction = transaction;
      _suiviAutoEpuise = false;
      _succesSignale = false;
      otpController.clear();

      if (transaction.estReussi) {
        _signalerSucces();
      }

      return _resultatDe(transaction);
    } on ApiException catch (erreur) {
      _errorMessage = erreur.message;
      return null;
    } catch (_) {
      _errorMessage = "Le paiement en ligne n'a pas pu démarrer. Réessayez.";
      return null;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Interroge le serveur, qui revérifie le statut réel auprès de SasPay.
  Future<ResultatPaiementSaspay> rafraichirStatut({
    bool silencieux = false,
  }) async {
    final transaction = _transaction;

    if (transaction == null) {
      return ResultatPaiementSaspay.enAttente;
    }

    if (transaction.estReussi) {
      _signalerSucces();
      notifyListeners();
      return ResultatPaiementSaspay.reussi;
    }

    try {
      final misAJour = await _repository.statutPaiementSaspay(transaction.id);

      // Une transaction SUCCESS ne redevient jamais autre chose.
      if (_transaction?.id != misAJour.id || _transaction?.estReussi == true) {
        return _resultatDe(_transaction ?? misAJour);
      }

      _transaction = misAJour;
      _errorMessage = null;

      if (misAJour.estReussi) {
        _signalerSucces();
      }

      return _resultatDe(misAJour);
    } on ApiException catch (erreur) {
      if (!silencieux || erreur.sessionExpiree) {
        _errorMessage = erreur.message;
      }
      return ResultatPaiementSaspay.enAttente;
    } catch (_) {
      if (!silencieux) {
        _errorMessage = 'Statut indisponible pour le moment. Réessayez.';
      }
      return ResultatPaiementSaspay.enAttente;
    } finally {
      notifyListeners();
    }
  }

  /// Confirme un code OTP demandé après la demande de paiement (softpay).
  Future<ResultatPaiementSaspay?> confirmerOtp() async {
    final transaction = _transaction;
    if (transaction == null || _isLoading) return null;

    final code = otpConfirmationController.text.trim();
    if (!RegExp(r'^\d{4,12}$').hasMatch(code)) {
      signalerErreur(
        'Le code de confirmation doit contenir entre 4 et 12 chiffres.',
      );
      return null;
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final misAJour = await _repository.confirmerOtpSaspay(
        transaction.id,
        code,
      );

      _transaction = misAJour;
      otpConfirmationController.clear();

      if (misAJour.estReussi) {
        _signalerSucces();
      }

      return _resultatDe(misAJour);
    } on ApiException catch (erreur) {
      _errorMessage = erreur.message;
      return null;
    } catch (_) {
      _errorMessage = "Le code n'a pas pu être confirmé. Réessayez.";
      return null;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Relance un paiement softpay échoué (même transaction, idempotence serveur).
  Future<ResultatPaiementSaspay?> relancer() async {
    final transaction = _transaction;
    if (transaction == null || _isLoading) return null;

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final misAJour = await _repository.relancerPaiementSaspay(
        transaction.id,
      );

      _transaction = misAJour;
      _suiviAutoEpuise = false;

      if (misAJour.estReussi) {
        _signalerSucces();
      }

      return _resultatDe(misAJour);
    } on ApiException catch (erreur) {
      _errorMessage = erreur.message;
      return null;
    } catch (_) {
      _errorMessage = "La relance n'a pas pu aboutir. Réessayez.";
      return null;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Annule la demande en cours (session checkout ou transaction en attente).
  Future<bool> annuler() async {
    final transaction = _transaction;
    if (transaction == null || transaction.estReussi) return transaction == null;

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _repository.annulerPaiementSaspay(transaction.id);
      _transaction = null;
      _suiviAutoEpuise = false;
      otpConfirmationController.clear();
      return true;
    } on ApiException catch (erreur) {
      _errorMessage = erreur.message;
      return false;
    } catch (_) {
      _errorMessage = "L'annulation n'a pas pu aboutir. Réessayez.";
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Déclaration manuelle d'un versement (mode historique).
  Future<bool> enregistrer() async {
    clearError();

    final montant = int.tryParse(
      montantController.text.replaceAll(RegExp(r'\D'), ''),
    );

    if (montant == null || montant < 1) {
      _errorMessage = 'Saisissez un montant supérieur à 0.';
      notifyListeners();
      return false;
    }

    if (montant > _loyer.reste) {
      _errorMessage =
          'Le montant dépasse le reste à payer (${formaterMontant(_loyer.reste)}).';
      notifyListeners();
      return false;
    }

    _isLoading = true;
    notifyListeners();

    try {
      await _repository.payer(
        mois: _loyer.mois,
        montant: montant,
        modePaiement: _modePaiement,
        note: noteController.text,
      );

      SignauxApp.paiements.value++;
      return true;
    } on ApiException catch (erreur) {
      _errorMessage = erreur.message;
      return false;
    } catch (_) {
      _errorMessage = "Le paiement n'a pas pu être enregistré. Réessayez.";
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    montantController.dispose();
    noteController.dispose();
    otpController.dispose();
    otpConfirmationController.dispose();
    super.dispose();
  }
}
