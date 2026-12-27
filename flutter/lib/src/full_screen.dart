import 'dart:async';
import 'dart:ui' show ImageFilter;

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
    this.closeAfter,
    this.adsInRow,
    this.minInterval = const Duration(seconds: 30),
    this.preload = true,
    this.style = const EasyAdStyle(),
    this.language,
    this.country,
    this.city,
    this.onViewed,
    this.onTap,
    EasyAdClient? client,
  }) : _client = client;

  final String zone;

  /// Image, vidéo, ou au choix d'EasyAd.
  final EasyAdMedia media;

  /// Attente avant de pouvoir fermer (15 secondes au plus). Par défaut : le réglage de la zone, sinon 5 secondes.
  /// Une vidéo terminée peut toujours être fermée.
  final Duration? closeAfter;

  /// Annonces à la suite, 1 ou 2. Par défaut : le réglage de la zone, sinon une seule.
  final int? adsInRow;

  /// Temps minimum entre deux publicités plein écran, toutes zones confondues.
  final Duration minInterval;

  /// Recharge une annonce après chaque affichage.
  final bool preload;
  final EasyAdStyle style;
  final String? language;
  final String? country;

  /// Ville de la personne, si votre application la connaît.
  final String? city;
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

  EasyAdAd? _ad, _second;
  Future<void>? _loadingSecond;
  DateTime? _at;
  Future<bool>? _loading;

  /// Une annonce est prête (chargée depuis moins de 25 minutes).
  bool get isReady => _ad != null && !_ad!.isExpired && DateTime.now().difference(_at!) < const Duration(minutes: 25);

  /// Charge une annonce d'avance. Renvoie false s'il n'y en a pas.
  Future<bool> load() {
    if (isReady) return Future.value(true);
    return _loading ??= _fetch(null).then((ad) {
      _loading = null;
      _ad = ad;
      _second = null;
      _at = DateTime.now();
      _loadingSecond = null;
      if (ad != null && (adsInRow ?? ad.adsInRow ?? 1) > 1) {
        late final Future<void> pending;
        pending = _fetch(ad).then((b) {
          // Une autre annonce, pour le même affichage ; sinon la première reste seule
          if (identical(_ad, ad) && b != null && (b.id == null || b.id != ad.id)) _second = b;
          if (identical(_loadingSecond, pending)) _loadingSecond = null;
        });
        _loadingSecond = pending;
      }
      return ad != null;
    });
  }

  Future<EasyAdAd?> _fetch(EasyAdAd? first) =>
      client.fetchAd(zone: zone, media: media, language: language ?? easyAdLanguage(null), country: country, city: city, exclude: [if (first?.id != null) first!.id!]);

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
    _showing = true;
    var clicked = false;
    try {
      // Zone réglée sur deux annonces : la deuxième peut être encore en route quand show() suit de près le chargement
      final pending = _loadingSecond;
      if (pending != null) await pending.timeout(const Duration(milliseconds: 1500), onTimeout: () {});
      final ads = [_ad!, if (_second != null && !_second!.isExpired) _second!];
      _ad = _second = null;
      await nav.push(PageRouteBuilder<void>(
        fullscreenDialog: true,
        transitionDuration: const Duration(milliseconds: 180),
        reverseTransitionDuration: const Duration(milliseconds: 120),
        pageBuilder: (_, __, ___) => _FullScreenPage(ads: ads, owner: this, onClicked: () => clicked = true),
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

/// Une ou deux annonces à la suite, dans la même page.
class _FullScreenPage extends StatefulWidget {
  const _FullScreenPage({required this.ads, required this.owner, required this.onClicked});
  final List<EasyAdAd> ads;
  final EasyAdFullScreen owner;
  final VoidCallback onClicked;

  @override
  State<_FullScreenPage> createState() => _FullScreenPageState();
}

class _FullScreenPageState extends State<_FullScreenPage> {
  int _index = 0;

  void _next() {
    if (_index < widget.ads.length - 1) {
      setState(() => _index++);
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) => _FullScreenAd(
        key: ValueKey(widget.ads[_index].token),
        ad: widget.ads[_index],
        position: _index + 1,
        total: widget.ads.length,
        owner: widget.owner,
        onClicked: widget.onClicked,
        onDone: _next,
      );
}

class _FullScreenAd extends StatefulWidget {
  const _FullScreenAd({super.key, required this.ad, required this.position, required this.total, required this.owner, required this.onClicked, required this.onDone});
  final EasyAdAd ad;
  final int position, total;
  final EasyAdFullScreen owner;
  final VoidCallback onClicked, onDone;

  @override
  State<_FullScreenAd> createState() => _FullScreenAdState();
}

class _FullScreenAdState extends State<_FullScreenAd> with WidgetsBindingObserver {
  static const _step = Duration(milliseconds: 250);
  static const _soft = Color(0xFFD5DDF0);
  late final Duration _delay = easyAdCloseDelay(widget.owner.closeAfter ?? ad.closeAfter ?? const Duration(seconds: 5));
  late Duration _left = _delay;
  late final ViewTracker _tracker;
  late final Timer _timer;
  Duration _clock = Duration.zero;
  // Vidéo entière prévue avec le son : il est actif au départ
  late bool _muted = !(ad.video?.sound ?? false);
  bool _active = true, _ended = false, _videoFailed = false, _mediaReady = false;

  EasyAdAd get ad => widget.ad;
  bool get _playVideo => ad.video != null && !ad.video!.gif && !_videoFailed;
  // Forme la plus proche de l'écran, gardée si le téléphone tourne pendant la lecture
  EasyAdSource? _videoShape, _imageShape;
  bool _shaped = false;
  String? get _picture => ad.video?.gif == true ? ad.video!.url : (_imageShape?.url ?? ad.creative?.url ?? ad.imageUrl);
  bool get _canClose => _left <= Duration.zero || _ended;
  bool get _last => widget.position == widget.total;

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
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_shaped) return;
    _shaped = true;
    final r = MediaQuery.sizeOf(context).aspectRatio;
    _videoShape = EasyAdSource.closest(ad.video?.sources ?? const [], r);
    _imageShape = EasyAdSource.closest(ad.imageSources, r);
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

  Widget? _media(BuildContext context) {
    if (_playVideo) {
      final v = ad.video!;
      return EasyAdVideoPlayer.create(
        context,
        EasyAdVideoRequest(
          url: _videoShape?.url ?? v.url, start: v.start, end: v.end, muted: _muted, paused: !_active, fit: BoxFit.contain,
          onReady: () => _mediaReady = true,
          onEnd: () => setState(() => _ended = true),
          onError: () {
            widget.owner.client.videoFailed(ad);
            setState(() {
              _videoFailed = true;
              _mediaReady = _picture == null;
            });
          },
        ),
      );
    }
    if (_picture == null) return null;
    return Image.network(
      _picture!,
      fit: BoxFit.contain,
      width: double.infinity,
      frameBuilder: (_, child, frame, __) {
        if (frame == null) return const AspectRatio(aspectRatio: 1.91);
        _mediaReady = true;
        return child;
      },
      errorBuilder: (_, __, ___) {
        _mediaReady = true;
        return const SizedBox(height: 120);
      },
    );
  }

  Widget _round({required Key key, required String label, required Widget child, VoidCallback? onTap}) => Semantics(
        button: true,
        enabled: onTap != null,
        label: label,
        excludeSemantics: true,
        child: Material(
          color: const Color(0xB30B1220),
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: key,
            onTap: onTap,
            // Un rond de 44, qui s'allonge quand il porte un mot
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44, maxHeight: 44),
              child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Center(widthFactor: 1, child: child)),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final fr = (widget.owner.language ?? easyAdLanguage(context) ?? 'fr').toLowerCase().startsWith('fr');
    final style = widget.owner.style;
    final seconds = (_left.inMilliseconds / 1000).ceil();
    final closeLabel = !_canClose
        ? (fr ? 'Fermeture possible dans $seconds secondes' : 'You can close in $seconds seconds')
        : _last
            ? (fr ? 'Fermer la publicité' : 'Close the ad')
            : (fr ? 'Annonce suivante' : 'Next ad');
    final media = _media(context);
    final app = ad.app;
    final icon = app?.iconUrl;
    final landscape = MediaQuery.sizeOf(context).aspectRatio > 1.1;
    // Vidéo ou image en hauteur : elle prend tout l'écran, les textes et le bouton par-dessus, en bas
    final tall = !landscape && media != null && (_playVideo ? _videoShape : (ad.video?.gif == true ? null : _imageShape))?.ratio == '9:16';
    final overlap = icon != null && media != null && !landscape && !tall;

    final texts = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (icon != null) ...[
        if (overlap) const SizedBox(height: 48) else Center(child: _AppIcon(url: icon)),
        const SizedBox(height: 14),
      ],
      Text(ad.title, textAlign: TextAlign.center, maxLines: media == null ? 5 : 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 24, height: 1.25, fontWeight: FontWeight.w800)),
      if (app != null) ...[
        const SizedBox(height: 8),
        Text.rich(
          TextSpan(children: [
            if (app.name != ad.title) TextSpan(text: '${app.name} · '),
            if (app.rating != null) ...[
              const WidgetSpan(alignment: PlaceholderAlignment.middle, child: Icon(Icons.star_rounded, size: 17, color: Color(0xFFFBBF24))),
              TextSpan(text: ' ${app.rating!.toStringAsFixed(1).replaceAll('.', fr ? ',' : '.')} · '),
            ],
            TextSpan(text: app.storeName),
          ]),
          textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ],
      if (ad.body.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(ad.body, textAlign: TextAlign.center, maxLines: media == null ? 8 : 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _soft, fontSize: 15, height: 1.4)),
      ],
    ]);
    final bottom = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FilledButton(
        key: const Key('easyad-cta'),
        onPressed: _open,
        style: FilledButton.styleFrom(
          backgroundColor: style.accent ?? const Color(0xFF2563EB),
          foregroundColor: style.accentText ?? Colors.white,
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(style.radius)),
        ),
        child: Text(ad.cta ?? 'EasyAd', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
      ),
      const SizedBox(height: 16),
      ExcludeSemantics(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: LinearProgressIndicator(
            minHeight: 3,
            value: _canClose || _delay == Duration.zero ? 1 : 1 - _left.inMilliseconds / _delay.inMilliseconds,
            backgroundColor: const Color(0x40FFFFFF),
            color: Colors.white,
          ),
        ),
      ),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: Text('${ad.label} · EasyAd${ad.isTest ? ' · test' : ''}', style: const TextStyle(color: _soft, fontSize: 12, fontWeight: FontWeight.w600))),
        if (widget.total > 1) Text(fr ? 'Annonce ${widget.position} sur ${widget.total}' : 'Ad ${widget.position} of ${widget.total}', style: const TextStyle(color: _soft, fontSize: 12, fontWeight: FontWeight.w600)),
      ]),
    ]);
    const side = EdgeInsets.symmetric(horizontal: 24);
    final together = Padding(padding: const EdgeInsets.fromLTRB(24, 56, 24, 14), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [texts, const SizedBox(height: 20), bottom]));
    final picture = media == null
        ? null
        : Semantics(link: true, label: '${ad.label} : ${ad.title}', child: GestureDetector(key: const Key('easyad-media'), behavior: HitTestBehavior.opaque, onTap: _open, child: media));

    final Widget content;
    if (tall) {
      content = Align(
        alignment: Alignment.bottomCenter,
        child: DecoratedBox(
          decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x000B1220), Color(0xE60B1220)])),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 48, 20, 14),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                if (icon != null) ...[
                  ClipRRect(borderRadius: BorderRadius.circular(13), child: Image.network(icon, width: 56, height: 56, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(ad.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 17, height: 1.25, fontWeight: FontWeight.w800)),
                    if (ad.body.isNotEmpty) Text(ad.body, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _soft, fontSize: 14, height: 1.35)),
                  ]),
                ),
              ]),
              const SizedBox(height: 14),
              bottom,
            ]),
          ),
        ),
      );
    } else if (picture == null || landscape) {
      final panel = Center(child: SingleChildScrollView(child: together));
      content = picture == null ? panel : Row(children: [Expanded(child: SizedBox.expand(child: picture)), Expanded(child: panel)]);
    } else {
      // En haut le média, à cheval dessus l'icône de l'application, puis les textes ; le bouton reste en bas
      content = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_playVideo) Expanded(child: picture) else Flexible(child: picture),
            Stack(clipBehavior: Clip.none, children: [
              Padding(padding: side + const EdgeInsets.only(top: 18, bottom: 18), child: texts),
              if (overlap) Positioned(top: -34, left: 0, right: 0, child: Center(child: _AppIcon(url: icon))),
            ]),
          ]),
        ),
        Padding(padding: side + const EdgeInsets.only(bottom: 14), child: bottom),
      ]);
    }

    return PopScope(
      canPop: _canClose && _last,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _canClose) widget.onDone();
      },
      child: Material(
        color: const Color(0xFF0B1220),
        child: Stack(fit: StackFit.expand, children: [
          // Fond : l'image de l'annonce, floutée et assombrie, pour que le texte reste lisible
          if (_picture != null || ad.imageUrl != null)
            ExcludeSemantics(
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 40, sigmaY: 40, tileMode: TileMode.clamp),
                child: Image.network(ad.imageUrl ?? _picture!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
              ),
            ),
          const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x660B1220), Color(0xD90B1220)]))),
          if (tall) Positioned.fill(child: picture!),
          SafeArea(top: picture == null || landscape, child: content),
          SafeArea(
            child: Align(
              alignment: AlignmentDirectional.topEnd,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (_playVideo) ...[
                    _round(
                      key: const Key('easyad-sound'),
                      label: _muted ? (fr ? 'Activer le son' : 'Unmute') : (fr ? 'Couper le son' : 'Mute'),
                      onTap: () => setState(() => _muted = !_muted),
                      child: Icon(_muted ? Icons.volume_off : Icons.volume_up, color: Colors.white, size: 20),
                    ),
                    const SizedBox(width: 8),
                  ],
                  _round(
                    key: const Key('easyad-close'),
                    label: closeLabel,
                    onTap: _canClose ? widget.onDone : null,
                    child: _canClose
                        ? _CloseMark(word: _last ? (fr ? 'Fermer' : 'Close') : (fr ? 'Suivante' : 'Next'), icon: _last ? Icons.close : Icons.skip_next)
                        : Text('$seconds', style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700)),
                  ),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// « Fermer » et sa croix ; après deux secondes, le texte se replie et seule la croix reste.
class _CloseMark extends StatefulWidget {
  const _CloseMark({required this.word, required this.icon});
  final String word;
  final IconData icon;

  @override
  State<_CloseMark> createState() => _CloseMarkState();
}

class _CloseMarkState extends State<_CloseMark> {
  bool _open = true;
  late final Timer _timer = Timer(const Duration(milliseconds: 2200), () => setState(() => _open = false));

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final time = MediaQuery.maybeOf(context)?.disableAnimations ?? false ? Duration.zero : const Duration(milliseconds: 450);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      ClipRect(
        child: AnimatedAlign(
          duration: time,
          curve: Curves.easeInOut,
          alignment: Alignment.centerLeft,
          widthFactor: _open ? 1 : 0,
          heightFactor: 1,
          child: AnimatedOpacity(
            duration: time,
            opacity: _open ? 1 : 0,
            child: Padding(
              padding: const EdgeInsets.only(left: 4, right: 6),
              child: Text(widget.word, maxLines: 1, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700)),
            ),
          ),
        ),
      ),
      Icon(widget.icon, color: Colors.white, size: 24),
    ]);
  }
}

class _AppIcon extends StatelessWidget {
  const _AppIcon({required this.url});
  final String url;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Image.network(url, width: 96, height: 96, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.square(dimension: 96)),
      );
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
    this.closeAfter,
    this.adsInRow,
    this.style = const EasyAdStyle(),
    this.language,
    this.country,
    this.city,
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

  /// Comme [EasyAdFullScreen.closeAfter] et [EasyAdFullScreen.adsInRow].
  final Duration? closeAfter;
  final int? adsInRow;
  final EasyAdStyle style;
  final String? language, country, city;

  /// Votre dernier mot, juste avant l'affichage (abonné, paiement en cours…).
  final bool Function()? canShow;
  final EasyAdClient? client;

  @override
  State<EasyAdAppOpen> createState() => _EasyAdAppOpenState();
}

class _EasyAdAppOpenState extends State<EasyAdAppOpen> with WidgetsBindingObserver {
  EasyAdClient get _client => widget.client ?? EasyAd.client;
  late final EasyAdFullScreen _ad = EasyAdFullScreen(
    zone: widget.zone, media: widget.media, closeAfter: widget.closeAfter, adsInRow: widget.adsInRow, style: widget.style,
    language: widget.language, country: widget.country, city: widget.city, client: widget.client, preload: false,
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
    // Deuxième annonce de la zone : attendue une seconde au plus
    if (ok) await _ad._loadingSecond?.timeout(const Duration(seconds: 1), onTimeout: () {});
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
