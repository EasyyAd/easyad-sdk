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

/// Emplacement publicitaire : charge une annonce, la rafraîchit, compte la vue (la moitié à l'écran pendant une
/// seconde) et ouvre la page de l'annonceur au toucher. Sans annonce, rien n'est affiché (sauf [placeholder]).
class EasyAdView extends StatefulWidget {
  const EasyAdView({
    super.key,
    required this.zone,
    this.variant = EasyAdVariant.native,
    this.style = const EasyAdStyle(),
    this.refresh = const Duration(seconds: 60),
    this.language,
    this.country,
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
  final EasyAdStyle style;

  /// Intervalle entre deux annonces (30 secondes au moins).
  final Duration refresh;

  /// Langue des annonces : par défaut celle de l'appareil.
  final String? language;
  final String? country;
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
  Timer? _timer;
  ViewTracker? _tracker;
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
    final every = widget.refresh < const Duration(seconds: 30) ? const Duration(seconds: 30) : widget.refresh;
    _timer = Timer.periodic(every, (_) {
      if (_active) _load();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  String? _language() {
    if (widget.language != null) return widget.language;
    try {
      return Localizations.maybeLocaleOf(context)?.toLanguageTag() ?? PlatformDispatcher.instance.locale.toLanguageTag();
    } catch (_) {
      return null;
    }
  }

  Future<void> _load() async {
    final ad = await _client.fetchAd(zone: widget.zone, language: _language(), country: widget.country);
    if (!mounted) return;
    setState(() {
      _ad = ad;
      _empty = ad == null;
    });
    _tick?.cancel();
    if (ad != null) {
      widget.onAdLoaded?.call(ad);
      _tracker = ViewTracker(() => _client.markViewed(ad));
      // La règle demande une seconde d'affilée : on remesure régulièrement, même sans défilement
      _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (_tracker?.done ?? true) {
          _tick?.cancel();
          return;
        }
        _clock += const Duration(milliseconds: 250);
        _tracker!.sample(_fraction, now: _now, active: _active);
      });
    } else {
      widget.onNoFill?.call();
    }
  }

  void _open() {
    final ad = _ad;
    if (ad == null) return;
    widget.onTap?.call(ad);
    launchUrl(Uri.parse(ad.clickUrl), mode: LaunchMode.externalApplication).catchError((_) => false);
  }

  @override
  Widget build(BuildContext context) {
    final ad = _ad;
    if (ad == null) return _empty ? (widget.placeholder ?? const SizedBox.shrink()) : const SizedBox.shrink();
    final child = widget.builder != null ? widget.builder!(context, EasyAdSlot(ad, _open)) : _DefaultAd(ad: ad, variant: widget.variant, style: widget.style, onTap: _open);
    return VisibilityDetector(
      key: _detectorKey,
      onVisibilityChanged: (info) {
        _fraction = info.visibleFraction;
        _tracker?.sample(_fraction, now: _now, active: _active);
      },
      child: Semantics(link: true, label: '${ad.label} : ${ad.title}', child: child),
    );
  }
}

class _DefaultAd extends StatelessWidget {
  const _DefaultAd({required this.ad, required this.variant, required this.style, required this.onTap});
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

    Widget body;
    if (variant == EasyAdVariant.banner) {
      body = Padding(
        padding: const EdgeInsets.all(10),
        child: Row(children: [
          if (ad.imageUrl != null)
            ClipRRect(borderRadius: BorderRadius.circular(style.radius - 6), child: Image.network(ad.imageUrl!, width: 48, height: 48, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox(width: 48, height: 48))),
          if (ad.imageUrl != null) const SizedBox(width: 10),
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
        if (ad.imageUrl != null)
          AspectRatio(aspectRatio: 1.91, child: Image.network(ad.imageUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => ColoredBox(color: border))),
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

/// Plateforme courante, pour l'agent utilisateur (« android », « ios »…).
String easyAdPlatform() {
  if (kIsWeb) return 'web';
  try {
    return Platform.operatingSystem;
  } catch (_) {
    return 'flutter';
  }
}
