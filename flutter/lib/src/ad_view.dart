import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
// material.dart reste l'import compatible avec toutes les versions de Flutter prises en charge.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:visibility_detector/visibility_detector.dart';

import 'ad.dart';
import 'client.dart';
import 'video.dart';
import 'visibility.dart';

/// Couleurs et arrondis de l'emplacement. Par défaut, ceux du thème de votre application.
class EasyAdStyle {
  const EasyAdStyle({this.background, this.text, this.muted, this.accent, this.accentText, this.border, this.radius = 14});
  final Color? background, text, muted, accent, accentText, border;
  final double radius;
}

/// Ce que reçoit votre propre affichage ([EasyAdView.builder]).
class EasyAdSlot {
  const EasyAdSlot(this.ad, this.open);
  final EasyAdAd ad;

  /// Ouvre la page de l'annonceur. À appeler au toucher.
  final VoidCallback open;
}

enum EasyAdVariant { native, banner }

/// Ouvre la page de l'annonceur, et le retient : le retour dans l'application ne déclenche pas de publicité d'ouverture.
void openEasyAd(EasyAdClient client, EasyAdAd ad) {
  client.leftForAd = true;
  launchUrl(Uri.parse(ad.clickUrl), mode: LaunchMode.externalApplication).then((ok) {
    if (!ok) client.leftForAd = false;
  }, onError: (_) {
    client.leftForAd = false;
  });
}

/// Langue de l'écran, sinon celle de l'appareil.
String? easyAdLanguage(BuildContext? context) {
  try {
    return (context == null ? null : Localizations.maybeLocaleOf(context)?.toLanguageTag()) ?? PlatformDispatcher.instance.locale.toLanguageTag();
  } catch (_) {
    return null;
  }
}

/// Emplacement publicitaire : charge une annonce, la rafraîchit, compte la vue (la moitié à l'écran pendant une
/// seconde) et ouvre la page de l'annonceur au toucher. Sans annonce, rien n'est affiché (sauf [placeholder]).
class EasyAdView extends StatefulWidget {
  const EasyAdView({
    super.key,
    required this.zone,
    this.variant = EasyAdVariant.native,
    this.media,
    this.sizes = const [],
    this.style = const EasyAdStyle(),
    this.refresh,
    this.language,
    this.country,
    this.city,
    this.placeholder,
    this.builder,
    this.client,
    this.onAdLoaded,
    this.onNoFill,
    this.onTap,
  });

  /// Clé de l'emplacement, créée dans partners.easyyad.com (plateforme → emplacements).
  final String zone;
  final EasyAdVariant variant;

  /// Image, vidéo, ou au choix. Par défaut : au choix en natif, sans vidéo en bandeau.
  final EasyAdMedia? media;

  /// Tailles de bannière acceptées, par préférence (`['320x50']`) : si l'annonceur a préparé un visuel à l'une
  /// d'elles, il est montré tel quel.
  final List<String> sizes;
  final EasyAdStyle style;

  /// Par défaut : le délai choisi par EasyAd (40 à 60 s à l'écran). Plus long : il l'allonge ; [Duration.zero] : pas de rotation.
  final Duration? refresh;

  /// Langue des annonces : par défaut celle de l'appareil.
  final String? language;
  final String? country;

  /// Ville de la personne, si votre application la connaît (« Bouaké ») : les annonces de sa ville passent en priorité.
  final String? city;
  final Widget? placeholder;

  /// Votre propre design : reçoit l'annonce et la fonction à appeler au toucher.
  final Widget Function(BuildContext context, EasyAdSlot slot)? builder;

  /// Par défaut : le client de [EasyAd.init].
  final EasyAdClient? client;
  final void Function(EasyAdAd ad)? onAdLoaded;
  final VoidCallback? onNoFill;
  final void Function(EasyAdAd ad)? onTap;

  @override
  State<EasyAdView> createState() => _EasyAdViewState();
}

class _EasyAdViewState extends State<EasyAdView> with WidgetsBindingObserver {
  EasyAdAd? _ad;
  bool _empty = false;
  Timer? _retry;
  ViewTracker? _tracker;
  AdRotation? _rotation;
  bool _busy = false, _onTop = true;
  Timer? _tick;
  double _fraction = 0;
  // Temps compté par le minuteur (250 ms par tour) : fiable même quand l'horloge de l'appareil change
  Duration _clock = Duration.zero;
  DateTime get _now => DateTime.fromMillisecondsSinceEpoch(0).add(_clock);
  bool _active = true;
  final Key _detectorKey = UniqueKey();

  EasyAdClient get _client => widget.client ?? EasyAd.client;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Une page recouverte par une autre reste montée, avec ses animations arrêtées : l'annonce n'y est pas vue
    // ignore: deprecated_member_use
    _onTop = TickerMode.of(context);
  }

  @override
  void didUpdateWidget(EasyAdView old) {
    super.didUpdateWidget(old);
    if (old.zone != widget.zone) _load();
  }

  bool get _live => _active && _onTop;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (active != _active) setState(() => _active = active);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _retry?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  int _turn = 0;

  Future<EasyAdAd?> _ask({bool rotation = false, List<String> exclude = const []}) {
    // Votre propre design ne montre une vidéo que si vous la demandez : l'annonceur ne paie pas un clip jamais affiché
    final media = widget.media ?? (widget.variant == EasyAdVariant.banner || widget.builder != null ? EasyAdMedia.noVideo : EasyAdMedia.any);
    return _client.fetchAd(
        zone: widget.zone, language: widget.language ?? easyAdLanguage(context), country: widget.country, city: widget.city, media: media, sizes: widget.sizes, rotation: rotation, exclude: exclude);
  }

  Future<void> _load() async {
    final mine = ++_turn;
    final ad = await _ask();
    if (!mounted || mine != _turn) return;
    _show(ad);
    if (ad == null) widget.onNoFill?.call();
  }

  void _show(EasyAdAd? ad) {
    setState(() {
      _ad = ad;
      _empty = ad == null;
    });
    _tick?.cancel();
    _retry?.cancel();
    _busy = false;
    if (ad == null) {
      // Emplacement vide : nouvel essai chaque minute, application au premier plan
      if (widget.refresh != Duration.zero) {
        _retry = Timer.periodic(const Duration(seconds: 60), (_) {
          if (_live) _load();
        });
      }
      return;
    }
    widget.onAdLoaded?.call(ad);
    final tracker = _tracker = ViewTracker(() => _client.markViewed(ad));
    final rotation = _rotation = AdRotation(ad.refresh, widget.refresh);
    // La règle demande une seconde d'affilée : on remesure régulièrement, même sans défilement. Ensuite, seul le temps
    // passé à l'écran compte pour la rotation.
    const step = Duration(milliseconds: 250);
    _tick = Timer.periodic(step, (_) {
      if (tracker.done && rotation.every == null) {
        _tick?.cancel();
        return;
      }
      _clock += step;
      tracker.sample(_fraction, now: _now, active: _live);
      if (rotation.sample(_live && _fraction >= minVisibleFraction, step) && !_busy) _rotate(ad);
    });
  }

  Future<void> _rotate(EasyAdAd current) async {
    _busy = true;
    final mine = ++_turn;
    final next = await _ask(rotation: true, exclude: [if (current.id != null) current.id!]);
    if (!mounted || mine != _turn) return;
    if (next == null) {
      // Rien de neuf : l'annonce en place reste
      _rotation?.missed();
      _busy = false;
      return;
    }
    // L'image est prête avant le changement : pas de cadre vide
    final image = next.creative?.url ?? (next.video == null ? next.imageUrl : null);
    if (image != null) {
      await precacheImage(NetworkImage(image), context, onError: (_, __) {}).timeout(const Duration(seconds: 5), onTimeout: () {});
      if (!mounted || mine != _turn) return;
    }
    _show(next);
  }

  void _open() {
    final ad = _ad;
    if (ad == null) return;
    widget.onTap?.call(ad);
    openEasyAd(_client, ad);
  }

  @override
  Widget build(BuildContext context) {
    final ad = _ad;
    if (ad == null) return _empty ? (widget.placeholder ?? const SizedBox.shrink()) : const SizedBox.shrink();
    final child = widget.builder != null ? widget.builder!(context, EasyAdSlot(ad, _open)) : _DefaultAd(ad: ad, variant: widget.variant, style: widget.style, onTap: _open, active: _active, onVideoFailed: () => _client.videoFailed(ad));
    return VisibilityDetector(
      key: _detectorKey,
      onVisibilityChanged: (info) {
        _fraction = info.visibleFraction;
        _tracker?.sample(_fraction, now: _now, active: _live);
      },
      child: Semantics(link: true, label: '${ad.label} : ${ad.title}', child: child),
    );
  }
}

class _DefaultAd extends StatelessWidget {
  const _DefaultAd({required this.ad, required this.variant, required this.style, required this.onTap, required this.active, required this.onVideoFailed});
  final bool active;
  final VoidCallback onVideoFailed;
  final EasyAdAd ad;
  final EasyAdVariant variant;
  final EasyAdStyle style;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final bg = style.background ?? cs.surface;
    final fg = style.text ?? cs.onSurface;
    final muted = style.muted ?? cs.onSurface.withValues(alpha: 0.62);
    final accent = style.accent ?? cs.primary;
    final accentText = style.accentText ?? cs.onPrimary;
    final border = style.border ?? cs.outlineVariant;
    final r = BorderRadius.circular(style.radius);
    final label = Text('${ad.label} · EasyAd${ad.isTest ? ' · test' : ''}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: muted));
    final cta = ad.cta == null
        ? null
        : DecoratedBox(
            decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(style.radius - 4)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Text(ad.cta!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: accentText)),
            ),
          );

    final creative = ad.creative;
    if (creative != null) {
      return GestureDetector(
        onTap: onTap,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: creative.width),
            child: AspectRatio(aspectRatio: creative.width / creative.height, child: Image.network(creative.url, fit: BoxFit.contain, errorBuilder: (_, __, ___) => ColoredBox(color: border))),
          ),
          label,
        ]),
      );
    }

    Widget body;
    if (variant == EasyAdVariant.banner) {
      final thumb = ad.imageUrl ?? ad.app?.iconUrl;
      body = Padding(
        padding: const EdgeInsets.all(10),
        child: Row(children: [
          if (thumb != null)
            ClipRRect(borderRadius: BorderRadius.circular(style.radius - 6), child: Image.network(thumb, width: 48, height: 48, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox(width: 48, height: 48))),
          if (thumb != null) const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              label,
              Text(ad.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: fg)),
              if (ad.body.isNotEmpty) Text(ad.body, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: muted)),
            ]),
          ),
          if (cta != null) ...[const SizedBox(width: 10), cta],
        ]),
      );
    } else {
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        if (ad.imageUrl != null || ad.video != null) AspectRatio(aspectRatio: 1.91, child: _InlineMedia(key: ValueKey(ad.token), ad: ad, active: active, empty: border, onFailed: onVideoFailed)),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            label,
            const SizedBox(height: 2),
            Text(ad.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: fg)),
            if (ad.body.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(ad.body, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: muted)),
            ],
            if (cta != null) ...[const SizedBox(height: 10), cta],
          ]),
        ),
      ]);
    }
    return Material(
      color: bg,
      shape: RoundedRectangleBorder(borderRadius: r, side: BorderSide(color: border, width: 0.5)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: body),
    );
  }
}

/// Image ou vidéo dans la page. La vidéo démarre sans le son et laisse la place à l'image si elle ne se lit pas.
class _InlineMedia extends StatefulWidget {
  const _InlineMedia({super.key, required this.ad, required this.active, required this.empty, required this.onFailed});
  final EasyAdAd ad;
  final bool active;
  final Color empty;
  final VoidCallback onFailed;

  @override
  State<_InlineMedia> createState() => _InlineMediaState();
}

class _InlineMediaState extends State<_InlineMedia> {
  bool _muted = true, _failed = false;

  @override
  Widget build(BuildContext context) {
    final v = widget.ad.video;
    if (v != null && !v.gif && !_failed) {
      return Stack(fit: StackFit.expand, children: [
        EasyAdVideoPlayer.create(
          context,
          EasyAdVideoRequest(url: EasyAdSource.closest(v.sources, 1.91)?.url ?? v.url, start: v.start, end: v.end, muted: _muted, paused: !widget.active, fit: BoxFit.cover, onError: () {
            widget.onFailed();
            setState(() => _failed = true);
          }),
        ),
        PositionedDirectional(
          end: 4,
          bottom: 4,
          child: IconButton(
            key: const Key('easyad-sound'),
            onPressed: () => setState(() => _muted = !_muted),
            style: IconButton.styleFrom(backgroundColor: const Color(0x990B1220), foregroundColor: Colors.white),
            icon: Icon(_muted ? Icons.volume_off : Icons.volume_up, size: 18, semanticLabel: _muted ? 'Activer le son' : 'Couper le son'),
          ),
        ),
      ]);
    }
    final url = v?.gif == true ? v!.url : (EasyAdSource.closest(widget.ad.imageSources, 1.91)?.url ?? widget.ad.imageUrl);
    return url == null ? ColoredBox(color: widget.empty) : Image.network(url, fit: BoxFit.cover, errorBuilder: (_, __, ___) => ColoredBox(color: widget.empty));
  }
}

/// Plateforme courante, pour l'agent utilisateur (« android », « ios »…).
String easyAdPlatform() {
  if (kIsWeb) return 'web';
  try {
    return Platform.operatingSystem;
  } catch (_) {
    return 'flutter';
  }
}
