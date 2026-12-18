// Règle de visibilité d'une annonce (la même que sur le web) : au moins la moitié de sa surface à l'écran,
// pendant au moins une seconde d'affilée. Logique pure, testée à part.

export const MIN_RATIO = 0.5;
export const MIN_MS = 1000;

/** Part visible d'un rectangle { x, y, width, height } dans l'écran { width, height }. */
export function visibleRatio(rect, screen) {
  if (!rect || !screen || rect.width <= 0 || rect.height <= 0) return 0;
  const w = Math.max(0, Math.min(rect.x + rect.width, screen.width) - Math.max(rect.x, 0));
  const h = Math.max(0, Math.min(rect.y + rect.height, screen.height) - Math.max(rect.y, 0));
  return (w * h) / (rect.width * rect.height);
}

/** Suit les mesures successives et appelle onViewed une seule fois quand la règle est remplie. */
export class ViewTracker {
  constructor(onViewed, { minRatio = MIN_RATIO, minMs = MIN_MS } = {}) {
    this.onViewed = onViewed;
    this.minRatio = minRatio;
    this.minMs = minMs;
    this.since = null;
    this.done = false;
  }

  /** Une mesure : rect et écran, au temps now (ms). active = l'application est au premier plan. */
  sample(rect, screen, now = Date.now(), active = true) {
    if (this.done) return true;
    if (active && visibleRatio(rect, screen) >= this.minRatio) {
      if (this.since == null) this.since = now;
      if (now - this.since >= this.minMs) {
        this.done = true;
        this.onViewed();
        return true;
      }
    } else {
      this.since = null;
    }
    return false;
  }

  reset() { this.since = null; this.done = false; }
}
