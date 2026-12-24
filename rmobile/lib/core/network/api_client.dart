import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:rmobile/core/config/app_config.dart';
import 'package:rmobile/core/session/session_store.dart';

class ApiException implements Exception {
  final String message;
  final int statut;

  const ApiException(this.message, {this.statut = 0});

  bool get sessionExpiree => statut == 401;

  @override
  String toString() => message;
}

/// Client HTTP unique de l'espace locataire.
/// Le jeton de session est ajouté automatiquement à chaque requête.
class ApiClient {
  ApiClient({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: AppConfig.urlApi,
              connectTimeout: const Duration(seconds: 12),
              receiveTimeout: const Duration(seconds: 20),
              headers: const {'Content-Type': 'application/json'},
            ),
          ) {
    if (kDebugMode) {
      debugPrint('[API] URL de base : ${AppConfig.urlApi}');
    }
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final jeton = await SessionStore.lireJeton();
          if (jeton != null && jeton.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $jeton';
          }
          handler.next(options);
        },
      ),
    );
  }

  final Dio _dio;

  Future<dynamic> get(String chemin, {Map<String, dynamic>? parametres}) {
    return _executer(() => _dio.get(chemin, queryParameters: parametres));
  }

  Future<dynamic> post(String chemin, {Object? donnees}) {
    return _executer(() => _dio.post(chemin, data: donnees));
  }

  Future<dynamic> patch(String chemin, {Object? donnees}) {
    return _executer(() => _dio.patch(chemin, data: donnees));
  }

  Future<dynamic> delete(String chemin) {
    return _executer(() => _dio.delete(chemin));
  }

  /// Télécharge un contenu binaire (PDF, image…).
  Future<List<int>> getOctets(String chemin) async {
    try {
      final reponse = await _dio.get<List<int>>(
        chemin,
        options: Options(responseType: ResponseType.bytes),
      );
      return reponse.data ?? const [];
    } on DioException catch (erreur) {
      throw _exception(erreur);
    }
  }

  Future<dynamic> _executer(Future<Response<dynamic>> Function() action) async {
    try {
      final reponse = await action();
      return reponse.data;
    } on DioException catch (erreur) {
      throw _exception(erreur);
    }
  }

  ApiException _exception(DioException erreur) {
    final statut = erreur.response?.statusCode ?? 0;
    final message = _messageUtilisateur(erreur, statut);

    if (kDebugMode) {
      debugPrint(
        '[API] ${erreur.requestOptions.method} ${erreur.requestOptions.path}'
        ' · ${erreur.type.name}${statut != 0 ? ' · HTTP $statut' : ''}'
        ' · ${_detailTechnique(erreur)}',
      );
    }

    return ApiException(message, statut: statut);
  }

  /// Message destiné au locataire : jamais de détail technique ni de message
  /// brut du serveur ou de l'agrégateur.
  String _messageUtilisateur(DioException erreur, int statut) {
    if (statut == 0 ||
        erreur.type == DioExceptionType.connectionTimeout ||
        erreur.type == DioExceptionType.receiveTimeout ||
        erreur.type == DioExceptionType.sendTimeout ||
        erreur.type == DioExceptionType.connectionError) {
      return 'Problème de connexion. Vérifiez votre réseau et réessayez.';
    }

    if (statut == 429) {
      return 'Trop de tentatives. Réessayez dans quelques instants.';
    }

    if (statut >= 500) {
      return 'Problème de connexion. Réessayez dans un instant.';
    }

    final message = _messageServeur(erreur.response?.data);
    if (message != null) return message;

    return 'Problème de connexion. Réessayez.';
  }

  String? _messageServeur(dynamic donnees) {
    var contenu = donnees;

    if (contenu is List<int>) {
      try {
        contenu = jsonDecode(utf8.decode(contenu));
      } catch (_) {
        contenu = null;
      }
    }

    if (contenu is! Map) return null;

    final message = contenu['message'];
    final texte = switch (message) {
      String value => value.trim(),
      List value => value.map((e) => '$e').join(' ').trim(),
      _ => '',
    };

    return _estMessageUtilisateur(texte) ? texte : null;
  }

  /// Filtré pour ne laisser passer qu'un message métier court et lisible.
  bool _estMessageUtilisateur(String texte) {
    if (texte.isEmpty || texte.length > 160 || texte.contains('\n')) {
      return false;
    }

    final minuscules = texte.toLowerCase();
    const marqueursTechniques = [
      'http',
      'exception',
      'error',
      'stack',
      'prisma',
      'saspay',
      'econn',
      'timeout',
      'sql',
      'nest',
      'dio',
    ];

    return !marqueursTechniques.any(minuscules.contains);
  }

  String _detailTechnique(DioException erreur) {
    final donnees = erreur.response?.data;
    if (donnees is Map) {
      final message = donnees['message'];
      if (message != null) return '$message';
    }
    return erreur.message ?? '';
  }
}
