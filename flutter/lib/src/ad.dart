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
  });

  final String? id;

  /// Jeton de cette diffusion : sert à compter la vue.
  final String token;

  /// Mention à afficher près de l'annonce (« Ad », « Annonce »…).
  final String label;
  final String format;
  final String title;
  final String body;
  final String? imageUrl;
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
    final exp = raw['expires_at'] is String ? DateTime.tryParse(raw['expires_at'] as String) : null;
    return EasyAdAd(
      id: raw['id']?.toString(),
      token: token,
      label: (raw['label'] as String?)?.trim().isNotEmpty == true ? raw['label'] as String : 'Ad',
      format: (raw['format'] as String?) ?? 'native',
      title: plain(raw['title']),
      body: plain(raw['body']),
      imageUrl: image is String && image.startsWith('https://') ? image : null,
      cta: (raw['cta'] as String?)?.trim().isNotEmpty == true ? raw['cta'] as String : null,
      clickUrl: click,
      expiresAt: exp ?? DateTime.now().add(const Duration(minutes: 30)),
      isTest: test || token.startsWith('test_'),
    );
  }
}
