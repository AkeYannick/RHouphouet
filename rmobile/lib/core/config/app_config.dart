/// Configuration de l'accès à l'API.
///
/// Par défaut l'application cible le serveur de production.
/// Surcharge possible au lancement pour le développement local :
/// `flutter run --dart-define=API_BASE_URL=http://10.0.2.2:5000/api`
class AppConfig {
  static const String _urlPersonnalisee = String.fromEnvironment(
    'API_BASE_URL',
  );

  static const String urlProduction = 'https://rhouphouet.onrender.com/api';

  static String get urlApi {
    if (_urlPersonnalisee.isNotEmpty) {
      return _urlPersonnalisee;
    }

    return urlProduction;
  }
}
