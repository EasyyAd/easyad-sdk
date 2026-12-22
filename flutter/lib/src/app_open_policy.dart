import 'dart:convert';

import 'client.dart';

/// Quand montrer une publicité à l'ouverture de l'application : pas aux premiers lancements, pas trop souvent, et
/// jamais au retour d'une page ouverte par une annonce.
class EasyAdAppOpenPolicy {
  EasyAdAppOpenPolicy({
    required this.storage,
    this.minInterval = const Duration(hours: 4),
    this.minBackground = const Duration(seconds: 30),
    this.skipFirstLaunches = 1,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final EasyAdStorage storage;
  final Duration minInterval;
  final Duration minBackground;
  final int skipFirstLaunches;
  final DateTime Function() _now;

  static const _key = 'easyad.app_open';
  int _launches = 0;
  DateTime? _lastShown;
  DateTime? _background;

  /// À appeler une fois au démarrage : relit l'état gardé et compte ce lancement.
  Future<void> launch() async {
    try {
      final s = jsonDecode(await storage.read(_key) ?? '{}');
      if (s is Map) {
        if (s['launches'] is int) _launches = s['launches'] as int;
        if (s['last'] is int) {
          final d = DateTime.fromMillisecondsSinceEpoch(s['last'] as int);
          if (!d.isAfter(_now())) _lastShown = d;
        }
      }
    } catch (_) {
      // État illisible : on repart de zéro
    }
    _launches++;
    await _save();
  }

  Future<void> _save() async {
    try {
      await storage.write(_key, jsonEncode({'launches': _launches, 'last': _lastShown?.millisecondsSinceEpoch}));
    } catch (_) {}
  }

  bool get allowed => _launches > skipFirstLaunches && (_lastShown == null || _now().difference(_lastShown!) >= minInterval);

  void background() => _background = _now();

  /// Retour au premier plan. [fromAd] : la personne revient d'une annonce.
  bool resume({bool fromAd = false}) {
    final since = _background;
    _background = null;
    return !fromAd && since != null && _now().difference(since) >= minBackground && allowed;
  }

  Future<void> shown() {
    _lastShown = _now();
    return _save();
  }
}
