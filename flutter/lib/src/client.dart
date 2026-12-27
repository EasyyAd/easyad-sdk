import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ad.dart';

/// Version du SDK (envoyée dans l'agent utilisateur).
const String easyAdSdkVersion = '1.4.1';

final RegExp _keyRe = RegExp(r'^pk_(test|live)_[A-Za-z0-9]{8,}$');
final RegExp _appRe = RegExp(r'^ea-app-[a-z0-9]{20}$');
final RegExp _subRe = RegExp(r'^[A-Za-z0-9._:@-]{1,64}$');

/// Stockage de l'identifiant anonyme d'installation. Par défaut : SharedPreferences.
abstract class EasyAdStorage {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

class _PrefsStorage implements EasyAdStorage {
  @override
  Future<String?> read(String key) async => (await SharedPreferences.getInstance()).getString(key);
  @override
  Future<void> write(String key, String value) async => (await SharedPreferences.getInstance()).setString(key, value);
}

/// Stockage en mémoire (tests, ou si vous ne voulez rien écrire sur l'appareil).
class MemoryEasyAdStorage implements EasyAdStorage {
  final Map<String, String> _m = {};
  @override
  Future<String?> read(String key) async => _m[key];
  @override
  Future<void> write(String key, String value) async => _m[key] = value;
}

/// Erreur de l'API EasyAd (seulement visible avec `throwErrors: true` ou `onError`).
class EasyAdException implements Exception {
  EasyAdException(this.message, {this.status, this.code});
  final String message;
  final int? status;
  final String? code;
  @override
  String toString() => 'EasyAdException($status${code != null ? ', $code' : ''}): $message';
}

/// Normalise une langue (« fr_ci » → « fr-CI »).
String? normalizeLanguage(String? locale) {
  if (locale == null || locale.isEmpty) return null;
  final m = RegExp(r'^([a-zA-Z]{2,3})(?:[-_]([a-zA-Z]{2}))?').firstMatch(locale);
  if (m == null) return null;
  final lang = m.group(1)!.toLowerCase();
  return m.group(2) != null ? '$lang-${m.group(2)!.toUpperCase()}' : lang;
}

/// Client de l'API EasyAd. Règle d'or : une panne d'EasyAd ne casse jamais votre application
/// (les méthodes renvoient null ou false, jamais d'exception, sauf avec `throwErrors: true`).
class EasyAdClient {
  EasyAdClient({
    this.publicKey,
    this.appId,
    this.packageName,
    this.testMode = false,
    String subId = 'app',
    String baseUrl = 'https://api.easyyad.com/api/v1',
    this.timeout = const Duration(seconds: 8),
    EasyAdStorage? storage,
    http.Client? httpClient,
    this.platform = 'flutter',
    this.onError,
    this.throwErrors = false,
  })  : subId = subId,
        baseUrl = baseUrl.replaceAll(RegExp(r'/+$'), ''),
        storage = storage ?? _PrefsStorage(),
        _http = httpClient ?? http.Client() {
    if ((publicKey == null) == (appId == null)) {
      throw ArgumentError("EasyAd : donnez l'identifiant de votre application (appId, publisher.easyyad.com) ou la clé publique de votre plateforme (publicKey, partners.easyyad.com), pas les deux.");
    }
    if (appId != null && !_appRe.hasMatch(appId!)) {
      throw ArgumentError("EasyAd : identifiant d'application invalide (ea-app-…). Copiez-le depuis publisher.easyyad.com, page Applications.");
    }
    if (publicKey != null && !_keyRe.hasMatch(publicKey!)) {
      throw ArgumentError('EasyAd : clé publique invalide. Utilisez votre clé pk_live_… (ou pk_test_… pour essayer), jamais une clé sk_….');
    }
    if (!_subRe.hasMatch(subId)) {
      throw ArgumentError('EasyAd : subId invalide (1 à 64 caractères : lettres, chiffres, . _ : @ -).');
    }
  }

  /// Identifiant de votre application (ea-app-…), créé dans publisher.easyyad.com.
  final String? appId;

  /// Compte revendeur : clé publique de votre plateforme (pk_live_… ou pk_test_…). Jamais la clé secrète.
  final String? publicKey;

  /// Nom de package Android ou bundle id iOS, comparé à celui de l'application inscrite. Lu tout seul par défaut.
  final String? packageName;

  /// Annonces factices, rien n'est compté ni payé (avec [appId] ; un compte revendeur utilise sa clé pk_test_…).
  final bool testMode;

  /// Votre identifiant pour cette application ou cet utilisateur.
  final String subId;
  final String baseUrl;
  final Duration timeout;
  final String platform;
  final void Function(Object error)? onError;
  final bool throwErrors;

  /// Où sont gardés l'identifiant d'installation et l'état des publicités d'ouverture.
  final EasyAdStorage storage;

  /// Vrai entre un clic sur une annonce et le retour dans l'application (pas de publicité d'ouverture à ce moment-là).
  bool leftForAd = false;
  final http.Client _http;

  String? _visitor;
  DateTime _pausedUntil = DateTime.fromMillisecondsSinceEpoch(0);
  final Set<String> _viewed = {}, _noVideo = {};

  /// La vidéo de cette annonce n'a pas pu être lue : sa vue sera comptée au prix de l'image. Le SDK le fait seul.
  void videoFailed(EasyAdAd ad) => _noVideo.add(ad.token);

  bool get isTest => testMode || (publicKey?.startsWith('pk_test_') ?? false);

  String? _package;

  /// Nom de package de l'application qui tourne, ou null s'il est illisible.
  Future<String?> package() async {
    if (packageName != null) return packageName;
    if (_package != null) return _package;
    try {
      _package = (await PackageInfo.fromPlatform().timeout(const Duration(seconds: 2))).packageName;
    } catch (_) {}
    return _package;
  }

  /// Identifiant anonyme de l'installation (aléatoire, jamais lié à l'utilisateur).
  Future<String> visitorId() async {
    if (_visitor != null) return _visitor!;
    String? id;
    try {
      id = await storage.read('easyad.visitor');
    } catch (_) {}
    if (id == null || !RegExp(r'^v_[0-9a-f]{32}$').hasMatch(id)) {
      final r = Random.secure();
      id = 'v_${List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
      try {
        await storage.write('easyad.visitor', id);
      } catch (_) {}
    }
    return _visitor = id;
  }

  Future<Map<String, dynamic>> _call(String method, String path, {Map<String, String?>? query, Map<String, dynamic>? body}) async {
    final q = <String, String>{};
    query?.forEach((k, v) {
      if (v != null && v.isNotEmpty) q[k] = v;
    });
    final uri = Uri.parse('$baseUrl$path').replace(queryParameters: q.isEmpty ? null : q);
    final headers = {if (appId != null) 'X-EasyAd-App': appId! else 'Authorization': 'Bearer $publicKey', 'Accept': 'application/json'};
    final http.Response res;
    if (method == 'POST') {
      headers['Content-Type'] = 'application/json';
      res = await _http.post(uri, headers: headers, body: jsonEncode(body ?? {})).timeout(timeout);
    } else {
      res = await _http.get(uri, headers: headers).timeout(timeout);
    }
    Map<String, dynamic> data = {};
    try {
      final d = jsonDecode(res.body);
      if (d is Map<String, dynamic>) data = d;
    } catch (_) {}
    if (res.statusCode == 429) {
      final wait = int.tryParse(res.headers['retry-after'] ?? '') ?? 60;
      _pausedUntil = DateTime.now().add(Duration(seconds: wait));
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw EasyAdException((data['message'] as String?) ?? 'HTTP ${res.statusCode}', status: res.statusCode, code: data['error'] as String?);
    }
    return data;
  }

  T? _fail<T>(Object e) {
    onError?.call(e);
    if (throwErrors) throw e;
    return null;
  }

  String get _space => appId != null ? '/app' : '/reseller';

  /// Demande une annonce pour un emplacement ([zone] : la clé de la zone, créée dans votre espace EasyAd).
  /// [city] : la ville de la personne, si votre application la connaît (« Bouaké »).
  /// Renvoie null quand il n'y en a pas, ou en cas de problème.
  Future<EasyAdAd?> fetchAd({required String zone, String? language, String? country, String? city, List<String> exclude = const [], bool rotation = false, String? subId, EasyAdMedia media = EasyAdMedia.any, List<String> sizes = const []}) async {
    try {
      if (zone.isEmpty) throw ArgumentError('EasyAd : zone manquante.');
      if (DateTime.now().isBefore(_pausedUntil)) return null;
      final data = await _call('GET', '$_space/ads', query: {
        'zone': zone,
        if (appId == null) 'sub_id': subId ?? this.subId,
        if (appId != null && testMode) 'test': '1',
        'package': await package(),
        'visitor': await visitorId(),
        'language': normalizeLanguage(language),
        'country': country != null && RegExp(r'^[A-Za-z]{2}$').hasMatch(country) ? country.toUpperCase() : null,
        'city': city == null || city.trim().isEmpty ? null : (city.trim().length > 80 ? city.trim().substring(0, 80) : city.trim()),
        if (rotation) 'rotation': '1',
        'exclude': exclude.where((e) => e.isNotEmpty).take(20).join(','),
        'media': media.value,
        // Tailles de bannière acceptées, par préférence (« 320x50 »)
        'sizes': sizes.where((s) => RegExp(r'^\d{2,4}x\d{2,4}$').hasMatch(s)).take(10).join(','),
        'user_agent': 'EasyAdSDK-Flutter/$easyAdSdkVersion ($platform)',
      });
      // Demande refusée (mauvaise application, zone d'un autre support…) : le développeur doit le savoir
      final reason = data['reason'];
      if (data['ad'] == null && reason is String && reason != 'no_fill') {
        onError?.call(EasyAdException((data['message'] as String?) ?? reason, code: reason));
      }
      return EasyAdAd.fromJson(data['ad'], test: data['test'] == true);
    } catch (e) {
      return _fail<EasyAdAd>(e);
    }
  }

  /// L'annonce a été vue (au moins la moitié à l'écran pendant une seconde) : la vue compte, une seule fois.
  /// [EasyAdView] s'en charge ; appelez-la vous-même seulement avec votre propre affichage.
  Future<bool> markViewed(EasyAdAd ad) async {
    if (_viewed.contains(ad.token)) return false;
    _viewed.add(ad.token);
    try {
      final data = await _call('POST', '$_space/views', body: {'token': ad.token, if (_noVideo.contains(ad.token)) 'shown': 'image'});
      return data['counted'] == true;
    } catch (e) {
      _viewed.remove(ad.token);
      return _fail<bool>(e) ?? false;
    }
  }

  void close() => _http.close();
}

/// Point d'entrée global : `EasyAd.init(appId: …)` une fois au démarrage, puis des [EasyAdView].
class EasyAd {
  EasyAd._();
  static EasyAdClient? _client;

  /// [appId] : l'identifiant de votre application (publisher.easyyad.com). Compte revendeur : [publicKey] à la place.
  static EasyAdClient init({String? appId, String? publicKey, bool testMode = false, String? packageName, String subId = 'app', String? baseUrl, void Function(Object)? onError, EasyAdStorage? storage, String? platform}) {
    _client = EasyAdClient(
      appId: appId,
      publicKey: publicKey,
      testMode: testMode,
      packageName: packageName,
      subId: subId,
      baseUrl: baseUrl ?? 'https://api.easyyad.com/api/v1',
      onError: onError,
      storage: storage,
      platform: platform ?? 'flutter',
    );
    return _client!;
  }

  /// Le client créé par [init] (ou un client de votre choix, par exemple dans les tests).
  static EasyAdClient get client {
    final c = _client;
    if (c == null) throw StateError('EasyAd : appelez EasyAd.init(appId: "ea-app-…") au démarrage de l\'application.');
    return c;
  }

  static set client(EasyAdClient c) => _client = c;
}
