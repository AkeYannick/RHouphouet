import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'package:rmobile/core/data/espace_locataire_repository.dart';
import 'package:rmobile/core/network/api_client.dart';
import 'package:rmobile/features/auth/model/user_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AuthViewModel extends ChangeNotifier {
  AuthViewModel({EspaceLocataireRepository? repository})
    : _repository = repository ?? EspaceLocataireRepository();

  final EspaceLocataireRepository _repository;

  final TextEditingController phoneController = TextEditingController();
  final TextEditingController motDePasseController = TextEditingController();
  final TextEditingController confirmationController = TextEditingController();

  bool _isLoading = false;
  String? _errorMessage;
  bool _motDePasseDefini = false;
  LocataireModel? _locataire;

  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  bool get motDePasseDefini => _motDePasseDefini;
  LocataireModel? get locataire => _locataire;

  /// Numéro saisi, sans espaces ni indicatif.
  String get telephoneSaisi =>
      phoneController.text.replaceAll(RegExp(r'\D'), '');

  /// Formate le numéro sous la forme : +225 •• •• •• 27 07
  String get maskedPhoneNumber {
    final digits = telephoneSaisi;
    if (digits.length >= 4) {
      final last4 = digits.substring(digits.length - 4);
      final p1 = last4.substring(0, 2);
      final p2 = last4.substring(2, 4);
      return "+225 •• •• •• $p1 $p2";
    }
    return "+225 •• •• •• •• ••";
  }

  void clearError() {
    if (_errorMessage != null) {
      _errorMessage = null;
      notifyListeners();
    }
  }

  /// Étape 1 : vérifie que le numéro est associé à un logement.
  /// Positionne [motDePasseDefini] pour savoir s'il faut créer ou saisir le mot de passe.
  Future<bool> verifierTelephone() async {
    clearError();

    if (telephoneSaisi.length < 10) {
      _errorMessage = 'Veuillez entrer un numéro valide à 10 chiffres.';
      notifyListeners();
      return false;
    }

    _isLoading = true;
    notifyListeners();

    try {
      _motDePasseDefini = await _repository.verifierTelephone(telephoneSaisi);
      return true;
    } on ApiException catch (erreur) {
      _errorMessage = erreur.message;
      return false;
    } catch (_) {
      _errorMessage =
          'Impossible de joindre le service. Vérifiez votre connexion et réessayez.';
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Première connexion : crée le mot de passe puis ouvre la session.
  Future<bool> definirMotDePasse() async {
    clearError();
    final motDePasse = motDePasseController.text;

    if (motDePasse.length < 8) {
      _errorMessage =
          'Le mot de passe doit contenir au moins 8 caractères.';
      notifyListeners();
      return false;
    }

    if (motDePasse != confirmationController.text) {
      _errorMessage = 'Les deux mots de passe ne correspondent pas.';
      notifyListeners();
      return false;
    }

    _isLoading = true;
    notifyListeners();

    try {
      _locataire = await _repository.definirMotDePasse(
        telephone: telephoneSaisi,
        motDePasse: motDePasse,
      );
      await _memoriserConnexion();
      return true;
    } on ApiException catch (erreur) {
      _errorMessage = erreur.message;
      return false;
    } catch (_) {
      _errorMessage =
          "Impossible de créer le mot de passe. Vérifiez votre connexion et réessayez.";
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Connexion avec le mot de passe déjà défini.
  Future<bool> connecter() async {
    clearError();
    final motDePasse = motDePasseController.text;

    if (motDePasse.isEmpty) {
      _errorMessage = 'Saisissez votre mot de passe.';
      notifyListeners();
      return false;
    }

    _isLoading = true;
    notifyListeners();

    try {
      _locataire = await _repository.connecter(
        telephone: telephoneSaisi,
        motDePasse: motDePasse,
      );
      await _memoriserConnexion();
      return true;
    } on ApiException catch (erreur) {
      _errorMessage = erreur.message;
      return false;
    } catch (_) {
      _errorMessage =
          'Connexion impossible. Vérifiez votre connexion et réessayez.';
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _memoriserConnexion() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('est_connecte', true);
    await prefs.setString('locataire_phone', telephoneSaisi);
  }

  /// Indique si l'appareil peut protéger la session par biométrie.
  Future<bool> biometrieDisponible() async {
    try {
      return await LocalAuthentication().isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    phoneController.dispose();
    motDePasseController.dispose();
    confirmationController.dispose();
    super.dispose();
  }
}
