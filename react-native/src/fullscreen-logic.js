// Règles des publicités plein écran, sans dépendance à React Native : testées avec Node.

/** Une annonce gardée d'avance n'est plus montrée après ce délai (son jeton de vue vaut 30 minutes). */
export const MAX_AGE_MS = 25 * 60e3;

/** Attente avant de pouvoir fermer : 5 secondes par défaut, 15 au plus. */
export function closeDelay(value) {
  if (value === undefined || value === null) return 5;                  // Number(null) vaut 0
  const n = Number(value);
  return Number.isFinite(n) ? Math.min(15, Math.max(0, Math.round(n))) : 5;
}

/** Réglage donné dans le code, sinon celui de la zone, sinon une seule annonce ; deux au plus. */
export const adsInRow = (option, ad) => ((option ?? ad?.adsInRow ?? 1) > 1 ? 2 : 1);

/** Attend la deuxième annonce si elle est encore en route, sans jamais retarder l'affichage de plus de `ms`. */
export const waitSecond = (pending, ms = 1500) => (pending ? Promise.race([Promise.resolve(pending).catch(() => {}), new Promise((r) => { setTimeout(r, ms); })]) : Promise.resolve());

/**
 * Parmi les formes disponibles, celle qui remplit le mieux la place (largeur × hauteur) ; null si aucune n'est proche.
 * @param {{ url: string, width: number, height: number }[]} sources
 */
export function closestSource(sources, width, height) {
  if (!(width > 0 && height > 0)) return null;
  let best = null;
  let gap = 0.35;
  for (const s of sources || []) {
    const d = Math.abs(Math.log(s.width / s.height) - Math.log(width / height));
    if (d < gap) { gap = d; best = s; }
  }
  return best;
}

/** Une seule publicité plein écran à la fois, et jamais deux coup sur coup. */
export class FullScreenController {
  constructor({ now = () => Date.now() } = {}) {
    this.now = now;
    this.current = null;            // { ad, next, options, resolve }
    this.lastClosedAt = null;
    this.mounted = 0;               // l'hôte est à l'écran (posé par EasyAdProvider)
    this._subs = new Set();
  }

  subscribe(fn) { this._subs.add(fn); return () => this._subs.delete(fn); }

  _emit() { for (const fn of [...this._subs]) fn(this.current); }

  /** Pourquoi une annonce ne peut pas s'afficher maintenant, ou null. */
  refusal(minIntervalSeconds = 30) {
    if (this.current) return 'busy';
    if (!this.mounted) return 'no_provider';
    if (this.lastClosedAt != null && this.now() - this.lastClosedAt < Math.max(0, minIntervalSeconds) * 1000) return 'too_soon';
    return null;
  }

  /** Affiche l'annonce (ou deux à la suite : `next`) ; la promesse se termine à la fermeture : { shown, clicked, reason }. */
  present(ad, options = {}, next = null) {
    if (!ad) return Promise.resolve({ shown: false, clicked: false, reason: 'not_ready' });
    const reason = this.refusal(options.minIntervalSeconds);
    if (reason) return Promise.resolve({ shown: false, clicked: false, reason });
    return new Promise((resolve) => {
      this.current = { ad, next, options, resolve, clicked: false };
      this._emit();
    });
  }

  clicked() { if (this.current) this.current.clicked = true; }

  close() {
    const c = this.current;
    if (!c) return;
    this.current = null;
    this.lastClosedAt = this.now();
    this._emit();
    c.resolve({ shown: true, clicked: c.clicked, reason: null });
  }
}

const KEY = 'easyad:app-open';

/**
 * Quand montrer une publicité à l'ouverture de l'application : pas aux premiers lancements, pas trop souvent,
 * et jamais au retour d'un clic sur une annonce.
 */
export class AppOpenPolicy {
  constructor({ storage = null, minIntervalMinutes = 240, minBackgroundSeconds = 30, skipFirstLaunches = 1, now = () => Date.now() } = {}) {
    this.storage = storage;
    this.minIntervalMs = Math.max(0, minIntervalMinutes) * 60e3;
    this.minBackgroundMs = Math.max(0, minBackgroundSeconds) * 1000;
    this.skip = Math.max(0, skipFirstLaunches);
    this.now = now;
    this.launches = 0;
    this.lastShownAt = null;
    this.backgroundAt = null;
  }

  /** À appeler une fois au démarrage : relit l'état gardé et compte ce lancement. */
  async launch() {
    if (this.storage) {
      try {
        const s = JSON.parse((await this.storage.getItem(KEY)) || '{}');
        if (Number.isFinite(s.launches)) this.launches = s.launches;
        if (Number.isFinite(s.lastShownAt) && s.lastShownAt <= this.now()) this.lastShownAt = s.lastShownAt;
      } catch { /* état illisible : on repart de zéro */ }
    }
    this.launches += 1;
    await this._save();
  }

  async _save() {
    if (!this.storage) return;
    try { await this.storage.setItem(KEY, JSON.stringify({ launches: this.launches, lastShownAt: this.lastShownAt })); } catch { /* rien */ }
  }

  _allowed() {
    // Sans stockage, on ne sait pas compter les lancements : seul l'intervalle s'applique
    if (this.storage && this.launches <= this.skip) return false;
    return this.lastShownAt == null || this.now() - this.lastShownAt >= this.minIntervalMs;
  }

  coldStart() { return this._allowed(); }

  background() { this.backgroundAt = this.now(); }

  /** Retour au premier plan. fromAd : la personne revient d'une page ouverte par une annonce. */
  resume({ fromAd = false } = {}) {
    const away = this.backgroundAt == null ? 0 : this.now() - this.backgroundAt;
    this.backgroundAt = null;
    return !fromAd && away >= this.minBackgroundMs && away > 0 && this._allowed();
  }

  shown() { this.lastShownAt = this.now(); return this._save(); }
}
