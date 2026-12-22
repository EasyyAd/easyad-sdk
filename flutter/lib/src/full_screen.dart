import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'ad.dart';
import 'ad_view.dart' show EasyAdStyle, easyAdLanguage, openEasyAd;
import 'app_open_policy.dart';
import 'client.dart';
import 'video.dart';
import 'visibility.dart';

/// Pourquoi une publicité plein écran ne s'est pas affichée.
enum EasyAdNotShown { notReady, busy, tooSoon, unavailable }

/// Résultat de [EasyAdFullScreen.show], connu à la fermeture.
class EasyAdFullScreenResult {
  const EasyAdFullScreenResult({required this.shown, this.clicked = false, this.reason});
  final bool shown;
  final bool clicked;
  final EasyAdNotShown? reason;
}

/// Attente avant de pouvoir fermer : 15 secondes au plus.
Duration easyAdCloseDelay(Duration d) => d.isNegative ? Duration.zero : (d > const Duration(seconds: 15) ? const Duration(seconds: 15) : d);

/// Publicité plein écran affichée quand vous l'appelez (fin d'un niveau, passage d'un écran à un autre…).
///
/// ```dart
/// final ad = EasyAdFullScreen(zone: 'interstitial')..load();
/// await ad.show(context);     // se termine à la fermeture ; rien ne s'affiche si aucune annonce n'est prête
/// ```
class EasyAdFullScreen {
  EasyAdFullScreen({
    required this.zone,
    this.media = EasyAdMedia.any,
    this.closeAfter = const Duration(seconds: 5),
    this.minInterval = const Duration(seconds: 30),
    this.preload = true,
    this.style = const EasyAdStyle(),
    this.language,
    this.country,
    this.onViewed,
    this.onTap,
    EasyAdClient? client,
  }) : _client = client;

  final String zone;

  /// Image, vidéo, ou au choix d'EasyAd.
  final EasyAdMedia media;

  /// Attente avant de pouvoir fermer (15 secondes au plus). Une vidéo terminée peut toujours être fermée.
  final Duration closeAfter;

  /// Temps minimum entre deux publicités plein écran, toutes zones confondues.
  final Duration minInterval;

  /// Recharge une annonce après chaque affichage.
  final bool preload;
  final EasyAdStyle style;
  final String? language;
  final String? country;
  final void Function(EasyAdAd ad)? onViewed;
  final void Function(EasyAdAd ad)? onTap;
  final EasyAdClient? _client;
  EasyAdClient get client => _client ?? EasyAd.client;

  static bool _showing = false;
  static final Stopwatch _sinceClosed = Stopwatch();
  static bool _everClosed = false;

  /// Une publicité plein écran est à l'écran.
  static bool get isShowing => _showing;

  @visibleForTesting
  static void reset() {
    _showing = false;
    _everClosed = false;
    _sinceClosed
      ..stop()
      ..reset();
  }

  EasyAdAd? _ad;
  DateTime? _at;
  Future<bool>? _loading;

  /// Une annonce est prête (chargée depuis moins de 25 minutes).
  bool get isReady => _ad != null && !_ad!.isExpired && DateTime.now().difference(_at!) < const Duration(minutes: 25);

  /// Charge une annonce d'avance. Renvoie false s'il n'y en a pas.
  Future<bool> load() {
    if (isReady) return Future.value(true);
    return _loading ??= client.fetchAd(zone: zone, media: media, language: language ?? easyAdLanguage(null), country: country).then((ad) {
      _loading = null;
      _ad = ad;
      _at = DateTime.now();
      return ad != null;
    });
  }

  EasyAdNotShown? get _refusal {
    if (_showing) return EasyAdNotShown.busy;
    if (_everClosed && _sinceClosed.elapsed < minInterval) return EasyAdNotShown.tooSoon;
    return null;
  }

  /// Affiche l'annonce prête et attend sa fermeture. Ne lève jamais d'erreur.
  Future<EasyAdFullScreenResult> show(BuildContext context) async {
    final no = _refusal;
    if (no != null) return EasyAdFullScreenResult(shown: false, reason: no);
    if (!isReady) {
      unawaited(load());
      return const EasyAdFullScreenResult(shown: false, reason: EasyAdNotShown.notReady);
    }
    final nav = Navigator.maybeOf(context, rootNavigator: true);
    if (nav == null) return const EasyAdFullScreenResult(shown: false, reason: EasyAdNotShown.unavailable);
    final ad = _ad!;
    _ad = null;
    _showing = true;
    var clicked = false;
    try {
      await nav.push(PageRouteBuilder<void>(
        fullscreenDialog: true,
        transitionDuration: const Duration(milliseconds: 180),
        reverseTransitionDuration: const Duration(milliseconds: 120),
        pageBuilder: (_, __, ___) => _FullScreenPage(ad: ad, owner: this, onClicked: () => clicked = true),
        transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
      ));
    } finally {
      _showing = false;
      _everClosed = true;
      _sinceClosed
        ..reset()
        ..start();
    }
    if (preload) unawaited(load());
    return EasyAdFullScreenResult(shown: true, clicked: clicked);
  }
}

class _FullScreenPage extends StatefulWidget {
  const _FullScreenPage({required this.ad, required this.owner, required this.onClicked});
  final EasyAdAd ad;
  final EasyAdFullScreen owner;
  final VoidCallback onClicked;

  @override
  State<_FullScreenPage> createState() => _FullScreenPageState();
}

class _FullScreenPageState extends State<_FullScreenPage> with WidgetsBindingObserver {
  static const _step = Duration(milliseconds: 250);
  late Duration _left = easyAdCloseDelay(widget.owner.closeAfter);
  late final ViewTracker _tracker;
  late final Timer _timer;
  Duration _clock = Duration.zero;
  bool _active = true, _muted = true, _ended = false, _videoFailed = false, _mediaReady = false;

  EasyAdAd get ad => widget.ad;
  bool get _playVideo => ad.video != null && !ad.video!.gif && !_videoFailed;
  String? get _picture => ad.video?.gif == true ? ad.video!.url : (ad.creative?.url ?? ad.imageUrl);
  bool get _canClose => _left <= Duration.zero || _ended;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // La vue ne compte qu'une fois le média affiché ; sans média, le texte est l'annonce
    _mediaReady = !_playVideo && _picture == null;
    _tracker = ViewTracker(() {
      widget.owner.client.markViewed(ad);
      widget.owner.onViewed?.call(ad);
    });
    _timer = Timer.periodic(_step, (_) {
      if (!_active) return;                                    // compte à rebours arrêté en arrière-plan
      _clock += _step;
      _tracker.sample(_mediaReady ? 1 : 0, now: DateTime.fromMillisecondsSinceEpoch(0).add(_clock));
      if (_left > Duration.zero) setState(() => _left -= _step);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (!active) _tracker.sample(0, now: DateTime.fromMillisecondsSinceEpoch(0).add(_clock), active: false);
    if (active != _active) setState(() => _active = active);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer.cancel();
    super.dispose();
  }

  void _open() {
    widget.onClicked();
    widget.owner.onTap?.call(ad);
    openEasyAd(widget.owner.client, ad);
  }

  @override
  Widget build(BuildContext context) {
    final fr = (widget.owner.language ?? easyAdLanguage(context) ?? 'fr').toLowerCase().startsWith('fr');
    final style = widget.owner.style;
    final seconds = (_left.inMilliseconds / 1000).ceil();
    final closeLabel = _canClose ? (fr ? 'Fermer la publicité' : 'Close the ad') : (fr ? 'Fermeture possible dans $seconds secondes' : 'You can close in $seconds seconds');

    Widget? media;
    if (_playVideo) {
      final v = ad.video!;
      media = EasyAdVideoPlayer.create(
        context,
        EasyAdVideoRequest(
          url: v.url, start: v.start, end: v.end, muted: _muted, paused: !_active, fit: BoxFit.contain,
          onReady: () => _mediaReady = true,
          onEnd: () => setState(() => _ended = true),
          onError: () => setState(() {
            _videoFailed = true;
            _mediaReady = _picture == null;
          }),
        ),
      );
    } else if (_picture != null) {
      media = Image.network(
        _picture!,
        fit: BoxFit.contain,
        frameBuilder: (_, child, frame, __) {
          if (frame != null) _mediaReady = true;
          return child;
        },
        errorBuilder: (_, __, ___) {
          _mediaReady = true;
          return const SizedBox.shrink();
        },
      );
    }

    Widget round({required Widget child, required String label, required Key key, VoidCallback? onTap, Color? color}) => Semantics(
          button: true,
          enabled: onTap != null,
          label: label,
          excludeSemantics: true,
          child: Material(
            color: color ?? Colors.white.withValues(alpha: 0.16),
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(key: key, onTap: onTap, child: SizedBox.square(dimension: 44, child: Center(child: child))),
          ),
        );

    return PopScope(
      canPop: _canClose,
      child: Material(
        color: const Color(0xFF0B1220),
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(children: [
                Expanded(child: Text('${ad.label} · EasyAd${ad.isTest ? ' · test' : ''}', style: const TextStyle(color: Color(0xFFC7D2EA), fontSize: 12, fontWeight: FontWeight.w600))),
                if (_playVideo) ...[
                  round(
                    key: const Key('easyad-sound'),
                    label: _muted ? (fr ? 'Activer le son' : 'Unmute') : (fr ? 'Couper le son' : 'Mute'),
                    onTap: () => setState(() => _muted = !_muted),
                    child: Icon(_muted ? Icons.volume_off : Icons.volume_up, color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 8),
                ],
                round(
                  key: const Key('easyad-close'),
                  label: closeLabel,
                  color: _canClose ? Colors.white : null,
                  onTap: _canClose ? () => Navigator.of(context).pop() : null,
                  child: _canClose
                      ? const Icon(Icons.close, color: Color(0xFF0B1220), size: 22)
                      : Text('$seconds', style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700)),
                ),
              ]),
            ),
            Expanded(
              child: media == null
                  ? const SizedBox.shrink()
                  : Semantics(link: true, label: '${ad.label} : ${ad.title}', child: GestureDetector(key: const Key('easyad-media'), behavior: HitTestBehavior.opaque, onTap: _open, child: SizedBox.expand(child: media))),
            ),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(ad.title, maxLines: media == null ? 5 : 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                if (ad.body.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(ad.body, maxLines: media == null ? 8 : 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFC7D2EA), fontSize: 15, height: 1.4)),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  key: const Key('easyad-cta'),
                  onPressed: _open,
                  style: FilledButton.styleFrom(
                    backgroundColor: style.accent ?? const Color(0xFF2563EB),
                    foregroundColor: style.accentText ?? Colors.white,
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(style.radius)),
                  ),
                  child: Text(ad.cta ?? 'EasyAd', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                ),
              ]),
            ),
            if (media == null) const Spacer(),
          ]),
        ),
      ),
    );
  }
}

/// Publicité à l'ouverture de l'application : au lancement et au retour au premier plan. À poser une fois, autour de
/// votre premier écran (sous MaterialApp) :
///
/// ```dart
/// MaterialApp(home: EasyAdAppOpen(zone: 'open', child: const HomePage()));
/// ```
///
/// Si l'annonce n'arrive pas à temps, l'application s'ouvre normalement : rien n'apparaît en retard.
class EasyAdAppOpen extends StatefulWidget {
  const EasyAdAppOpen({
    super.key,
    required this.zone,
    required this.child,
    this.enabled = true,
    this.onLaunch = true,
    this.onResume = true,
    this.minInterval = const Duration(hours: 4),
    this.minBackground = const Duration(seconds: 30),
    this.skipFirstLaunches = 1,
    this.timeout = const Duration(seconds: 3),
    this.media = EasyAdMedia.any,
    this.closeAfter = const Duration(seconds: 5),
    this.style = const EasyAdStyle(),
    this.language,
    this.country,
    this.canShow,
    this.client,
  });

  final String zone;
  final Widget child;
  final bool enabled, onLaunch, onResume;

  /// Temps entre deux publicités d'ouverture.
  final Duration minInterval;

  /// Absence minimum avant une publicité au retour.
  final Duration minBackground;

  /// Premiers lancements sans publicité.
  final int skipFirstLaunches;

  /// Au-delà de ce délai, l'application s'ouvre sans publicité.
  final Duration timeout;
  final EasyAdMedia media;
  final Duration closeAfter;
  final EasyAdStyle style;
  final String? language, country;

  /// Votre dernier mot, juste avant l'affichage (abonné, paiement en cours…).
  final bool Function()? canShow;
  final EasyAdClient? client;

  @override
  State<EasyAdAppOpen> createState() => _EasyAdAppOpenState();
}

class _EasyAdAppOpenState extends State<EasyAdAppOpen> with WidgetsBindingObserver {
  EasyAdClient get _client => widget.client ?? EasyAd.client;
  late final EasyAdFullScreen _ad = EasyAdFullScreen(
    zone: widget.zone, media: widget.media, closeAfter: widget.closeAfter, style: widget.style,
    language: widget.language, country: widget.country, client: widget.client, preload: false,
  );
  late final EasyAdAppOpenPolicy _policy = EasyAdAppOpenPolicy(
    storage: _client.storage, minInterval: widget.minInterval, minBackground: widget.minBackground, skipFirstLaunches: widget.skipFirstLaunches,
  );
  bool _active = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _policy.launch().then((_) {
      if (mounted && widget.enabled && widget.onLaunch && _policy.allowed) _tryShow();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.paused) _policy.background();
    if (state == AppLifecycleState.resumed) {
      final fromAd = _client.leftForAd;
      _client.leftForAd = false;
      if (_policy.resume(fromAd: fromAd) && widget.enabled && widget.onResume) _tryShow();
    }
  }

  Future<void> _tryShow() async {
    final ok = await _ad.load().timeout(widget.timeout, onTimeout: () => false);
    if (!ok || !mounted || !_active || !(widget.canShow?.call() ?? true)) return;
    final show = _ad.show(context);
    // show() pose l'annonce tout de suite, ou refuse (autre publicité à l'écran, trop tôt)
    if (EasyAdFullScreen.isShowing) unawaited(_policy.shown());
    await show;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
