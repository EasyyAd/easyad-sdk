/// Règle de visibilité d'une annonce (la même que sur le web) : au moins la moitié de sa surface à l'écran,
/// pendant au moins une seconde d'affilée.
const double minVisibleFraction = 0.5;
const Duration minVisibleDuration = Duration(seconds: 1);

/// Part visible d'un rectangle dans l'écran (0 à 1).
double visibleFraction(double x, double y, double width, double height, double screenWidth, double screenHeight) {
  if (width <= 0 || height <= 0) return 0;
  final w = (x + width).clamp(0, screenWidth) - x.clamp(0, screenWidth);
  final h = (y + height).clamp(0, screenHeight) - y.clamp(0, screenHeight);
  if (w <= 0 || h <= 0) return 0;
  return (w * h) / (width * height);
}

/// Suit les mesures successives et appelle [onViewed] une seule fois quand la règle est remplie.
class ViewTracker {
  ViewTracker(this.onViewed, {this.minFraction = minVisibleFraction, this.minDuration = minVisibleDuration});

  final void Function() onViewed;
  final double minFraction;
  final Duration minDuration;
  DateTime? _since;
  bool _done = false;

  bool get done => _done;

  /// Une mesure : la part visible, au moment [now]. [active] : l'application est au premier plan.
  bool sample(double fraction, {DateTime? now, bool active = true}) {
    if (_done) return true;
    final t = now ?? DateTime.now();
    if (active && fraction >= minFraction) {
      _since ??= t;
      if (t.difference(_since!) >= minDuration) {
        _done = true;
        onViewed();
        return true;
      }
    } else {
      _since = null;
    }
    return false;
  }

  void reset() {
    _since = null;
    _done = false;
  }
}

/// Temps passé à l'écran par une annonce, et moment de laisser la place à la suivante. Le délai vient d'EasyAd ;
/// l'application peut l'allonger ou couper la rotation, pas le raccourcir. Sans autre annonce, on redemande moins souvent.
class AdRotation {
  AdRotation(Duration? server, Duration? own)
      : _every = server == null || own == Duration.zero
            ? null
            : [const Duration(seconds: 30), server, own ?? Duration.zero].reduce((a, b) => a > b ? a : b);

  static const Duration _longest = Duration(minutes: 5);
  Duration? _every;
  Duration _time = Duration.zero;

  Duration? get every => _every;

  /// Ajoute [step] si l'annonce est [visible]. Renvoie true quand elle a fait son temps.
  bool sample(bool visible, Duration step) {
    final every = _every;
    if (every == null || !visible) return false;
    _time += step;
    return _time >= every;
  }

  void missed() {
    _time = Duration.zero;
    final every = _every;
    if (every == null || every >= _longest) return;
    _every = every * 2 > _longest ? _longest : every * 2;
  }
}
