import 'dart:math' as math;

/// Contenu demandé pour un emplacement : au choix d'EasyAd, une image, une vidéo, ou tout sauf la vidéo.
enum EasyAdMedia {
  any('any'),
  image('image'),
  video('video'),
  noVideo('no_video');

  const EasyAdMedia(this.value);
  final String value;
}

/// La même image ou vidéo à une autre forme : 9:16, 16:9, 1:1 ou 4:5.
class EasyAdSource {
  const EasyAdSource({required this.url, required this.ratio, required this.width, required this.height});
  final String url, ratio;
  final double width, height;

  static List<EasyAdSource> listFrom(Object? raw) => [
        if (raw is List)
          for (final s in raw.take(8))
            if (s is Map && s['url'] is String && (s['url'] as String).startsWith('https://') && s['w'] is num && s['h'] is num && (s['w'] as num) > 0 && (s['h'] as num) > 0)
              EasyAdSource(url: s['url'] as String, ratio: '${s['ratio'] ?? ''}', width: (s['w'] as num).toDouble(), height: (s['h'] as num).toDouble()),
      ];

  /// Celle qui remplit le mieux une place de cette forme (largeur / hauteur) ; null si aucune n'est proche.
  static EasyAdSource? closest(List<EasyAdSource> sources, double aspectRatio) {
    if (!(aspectRatio > 0) || !aspectRatio.isFinite) return null;
    EasyAdSource? best;
    var gap = 0.35;
    for (final s in sources) {
      final d = (math.log(s.width / s.height) - math.log(aspectRatio)).abs();
      if (d < gap) {
        gap = d;
        best = s;
      }
    }
    return best;
  }
}

/// Vidéo (ou GIF) d'une annonce, avec l'extrait choisi par l'annonceur.
class EasyAdVideo {
  const EasyAdVideo({required this.url, required this.gif, this.start, this.end, this.sound = false, this.sources = const []});
  final String url;
  final bool gif;
  final Duration? start, end;

  /// Vidéo entière en plein écran, prévue avec le son.
  final bool sound;
  final List<EasyAdSource> sources;

  static EasyAdVideo? fromJson(Object? raw) {
    if (raw is! Map || raw['url'] is! String || !(raw['url'] as String).startsWith('https://')) return null;
    Duration? at(Object? v) => v is num && v >= 0 ? Duration(milliseconds: (v * 1000).round()) : null;
    return EasyAdVideo(url: raw['url'] as String, gif: raw['gif'] == true, start: at(raw['start']), end: at(raw['end']), sound: raw['sound'] == true, sources: EasyAdSource.listFrom(raw['sources']));
  }
}

/// Visuel fait par l'annonceur à une taille exacte (option `sizes`) : à montrer tel quel.
class EasyAdCreative {
  const EasyAdCreative({required this.url, required this.width, required this.height});
  final String url;
  final double width, height;

  static EasyAdCreative? fromJson(Object? raw) {
    if (raw is! Map || raw['url'] is! String || !(raw['url'] as String).startsWith('https://')) return null;
    final w = raw['w'], h = raw['h'];
    if (w is! num || h is! num || w <= 0 || h <= 0) return null;
    return EasyAdCreative(url: raw['url'] as String, width: w.toDouble(), height: h.toDouble());
  }
}

/// Application promue par l'annonce, d'après sa fiche Google Play ou App Store.
class EasyAdApp {
  const EasyAdApp({required this.name, this.iconUrl, this.developer, this.rating, required this.store});
  final String name;
  final String? iconUrl;
  final String? developer;

  /// Note de la fiche, sur 5.
  final double? rating;

  /// « google_play » ou « app_store ».
  final String store;
  String get storeName => store == 'app_store' ? 'App Store' : 'Google Play';

  static EasyAdApp? fromJson(Object? raw) {
    if (raw is! Map || raw['name'] is! String || (raw['name'] as String).isEmpty) return null;
    final icon = raw['icon'];
    final rating = raw['rating'];
    return EasyAdApp(
      name: raw['name'] as String,
      iconUrl: icon is String && icon.startsWith('https://') ? icon : null,
      developer: raw['developer'] is String ? raw['developer'] as String : null,
      rating: rating is num && rating > 0 && rating <= 5 ? rating.toDouble() : null,
      store: raw['store'] == 'app_store' ? 'app_store' : 'google_play',
    );
  }
}

/// Une annonce EasyAd, prête à afficher avec votre propre design.
class EasyAdAd {
  const EasyAdAd({
    required this.id,
    required this.token,
    required this.label,
    required this.format,
    required this.title,
    required this.body,
    required this.imageUrl,
    required this.cta,
    required this.clickUrl,
    required this.expiresAt,
    required this.isTest,
    this.video,
    this.creative,
    this.app,
    this.adsInRow,
    this.closeAfter,
    this.refresh,
    this.imageSources = const [],
  });

  /// La même image à d'autres formes ; vide si l'annonceur n'en a pas.
  final List<EasyAdSource> imageSources;

  /// Temps à l'écran avant l'annonce suivante, choisi par EasyAd (null : pas de rotation).
  final Duration? refresh;

  final String? id;

  /// Jeton de cette diffusion : sert à compter la vue.
  final String token;

  /// Mention à afficher près de l'annonce (« Ad », « Annonce »…).
  final String label;
  final String format;
  final String title;
  final String body;
  final String? imageUrl;
  final EasyAdVideo? video;
  final EasyAdCreative? creative;

  /// Présent quand l'annonce fait installer une application.
  final EasyAdApp? app;

  /// Réglages plein écran de la zone, choisis dans votre espace (null : pas de réglage).
  final int? adsInRow;
  final Duration? closeAfter;
  final String? cta;

  /// Page de l'annonceur (lien suivi EasyAd) : à ouvrir au toucher.
  final String clickUrl;
  final DateTime expiresAt;

  /// Annonce factice (clé pk_test_…) : rien n'est compté ni payé.
  final bool isTest;

  bool get isExpired => DateTime.now().isAfter(expiresAt);

  static EasyAdAd? fromJson(Object? raw, {bool test = false}) {
    if (raw is! Map) return null;
    final token = raw['token'];
    final click = raw['click_url'];
    if (token is! String || click is! String || !click.startsWith('https://')) return null;
    final image = raw['image_url'];
    // Liens écrits par l'annonceur : l'API les remplace par des liens suivis ; on réaffiche le texte d'origine
    String plain(Object? s) {
      var t = (s ?? '').toString();
      final links = raw['body_links'];
      if (links is List) {
        for (final l in links) {
          if (l is Map && l['url'] is String && (l['url'] as String).isNotEmpty) {
            t = t.split(l['url'] as String).join((l['text'] ?? '').toString());
          }
        }
      }
      return t;
    }
    final settings = raw['settings'];
    int? setting(String k) => settings is Map && settings[k] is num ? (settings[k] as num).toInt() : null;
    final close = setting('close_after_seconds');
    final exp = raw['expires_at'] is String ? DateTime.tryParse(raw['expires_at'] as String) : null;
    return EasyAdAd(
      id: raw['id']?.toString(),
      token: token,
      refresh: !raw.containsKey('refresh_seconds')
          ? const Duration(seconds: 60)
          : raw['refresh_seconds'] is num && (raw['refresh_seconds'] as num) > 0
              ? Duration(seconds: (raw['refresh_seconds'] as num).round())
              : null,
      label: (raw['label'] as String?)?.trim().isNotEmpty == true ? raw['label'] as String : 'Ad',
      format: (raw['format'] as String?) ?? 'native',
      title: plain(raw['title']),
      body: plain(raw['body']),
      imageUrl: image is String && image.startsWith('https://') ? image : null,
      cta: (raw['cta'] as String?)?.trim().isNotEmpty == true ? raw['cta'] as String : null,
      clickUrl: click,
      expiresAt: exp ?? DateTime.now().add(const Duration(minutes: 30)),
      imageSources: EasyAdSource.listFrom(raw['image_sources']),
      video: EasyAdVideo.fromJson(raw['video']),
      creative: EasyAdCreative.fromJson(raw['creative']),
      app: EasyAdApp.fromJson(raw['app']),
      adsInRow: setting('ads_count'),
      closeAfter: close == null ? null : Duration(seconds: close),
      isTest: test || token.startsWith('test_'),
    );
  }
}
