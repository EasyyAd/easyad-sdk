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

/** refreshSeconds={0} ou {false} : l'emplacement garde son annonce. */
export const rotationOff = (own) => own === 0 || own === false;

/**
 * Temps passé à l'écran par une annonce, et moment de laisser la place à la suivante. Le délai vient d'EasyAd ;
 * l'application peut l'allonger, pas le raccourcir. Sans autre annonce à montrer, on redemande de moins en moins souvent.
 */
export class Rotation {
  constructor(server, own) {
    this.every = !server || rotationOff(own) ? null : Math.max(30, server, Number(own) || 0) * 1000;
    this.time = 0;
    this.last = null;
  }

  /** Une mesure. Renvoie true quand l'annonce a fait son temps. */
  sample(visible, now = Date.now()) {
    // Une mesure en retard (minuteur gelé en arrière-plan) ne compte pas pour plus de deux secondes
    if (visible && this.last != null) this.time += Math.max(0, Math.min(2000, now - this.last));
    this.last = visible ? now : null;
    return this.every != null && visible && this.time >= this.every;
  }

  missed() {
    this.time = 0;
    if (this.every != null) this.every = Math.max(this.every, Math.min(300000, this.every * 2));
  }
}
