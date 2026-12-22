// Client de l'API revendeur EasyAd pour les applications mobiles : sans dépendance à React Native,
// donc testable avec Node. Règle d'or : une panne d'EasyAd ne casse jamais l'application (null, jamais d'exception).

export const VERSION = '1.1.0';

/** Médias acceptés par un emplacement : au choix d'EasyAd, une image, une vidéo, ou tout sauf la vidéo. */
export const MEDIA = ['any', 'image', 'video', 'no_video'];

const https = (u) => (typeof u === 'string' && /^https:\/\//.test(u) ? u : null);
const seconds = (v) => (Number.isFinite(v) && v >= 0 ? v : null);
export const DEFAULT_BASE_URL = 'https://api.easyyad.com/api/v1';

const KEY_RE = /^pk_(test|live)_[A-Za-z0-9]{8,}$/;
const SUB_RE = /^[A-Za-z0-9._:@-]{1,64}$/;

/** Identifiant anonyme d'installation : aléatoire, jamais lié à l'utilisateur. */
export function randomId() {
  const bytes = new Uint8Array(16);
  const c = globalThis.crypto;
  if (c && typeof c.getRandomValues === 'function') c.getRandomValues(bytes);
  else for (let i = 0; i < 16; i++) bytes[i] = Math.floor(Math.random() * 256);
  return 'v_' + Array.from(bytes, (b) => b.toString(16).padStart(2, '0')).join('');
}

/** Langue de l'appareil sous la forme « fr » ou « fr-CI ». */
export function normalizeLanguage(locale) {
  if (!locale || typeof locale !== 'string') return undefined;
  const m = locale.replace('_', '-').match(/^([a-zA-Z]{2,3})(?:-([a-zA-Z]{2}))?/);
  return m ? (m[2] ? `${m[1].toLowerCase()}-${m[2].toUpperCase()}` : m[1].toLowerCase()) : undefined;
}

/**
 * Une annonce telle que l'API la renvoie, avec quelques aides.
 * @typedef {object} EasyAdAd
 */
/** Liens écrits par l'annonceur : l'API les remplace par des liens suivis ; on réaffiche le texte d'origine (toute l'annonce mène déjà au lien suivi). */
function plainText(s, links) {
  let t = String(s ?? '');
  for (const l of Array.isArray(links) ? links : []) if (l && l.url) t = t.split(l.url).join(l.text || '');
  return t;
}

function shapeAd(raw, test) {
  if (!raw || typeof raw !== 'object' || typeof raw.token !== 'string' || typeof raw.click_url !== 'string') return null;
  if (!/^https:\/\//.test(raw.click_url)) return null;
  return {
    id: raw.id ?? null,
    token: raw.token,
    label: raw.label || 'Ad',
    format: raw.format || 'native',
    title: plainText(raw.title, raw.body_links),
    body: plainText(raw.body, raw.body_links),
    imageUrl: https(raw.image_url),
    // Vidéo de l'annonceur (ou GIF), avec l'extrait à jouer quand il en a choisi un
    video: raw.video && https(raw.video.url)
      ? { url: raw.video.url, gif: Boolean(raw.video.gif), start: seconds(raw.video.start), end: seconds(raw.video.end) } : null,
    // Visuel fait par l'annonceur à une taille exacte (option « sizes ») : à montrer tel quel
    creative: raw.creative && https(raw.creative.url) && raw.creative.w > 0 && raw.creative.h > 0
      ? { url: raw.creative.url, width: raw.creative.w, height: raw.creative.h } : null,
    cta: raw.cta || null,
    clickUrl: raw.click_url,
    expiresAt: raw.expires_at ? Date.parse(raw.expires_at) : Date.now() + 30 * 60e3,
    isTest: Boolean(test) || raw.token.startsWith('test_'),
  };
}

export class EasyAdClient {
  /**
   * @param {object} o
   * @param {string} o.publicKey     clé publique de votre plateforme (pk_live_… ou pk_test_…), jamais la clé secrète
   * @param {string} [o.subId]       votre identifiant pour cette application ou cet utilisateur (« app » par défaut)
   * @param {string} [o.baseUrl]
   * @param {number} [o.timeoutMs]
   * @param {object} [o.storage]     { getItem, setItem } asynchrones (AsyncStorage) : garde l'identifiant d'installation
   * @param {string} [o.platform]    « ios », « android »… (ajouté à l'agent utilisateur)
   * @param {Function} [o.fetch]
   * @param {Function} [o.onError]   appelé avec chaque erreur avalée
   * @param {boolean} [o.throwErrors] lève les erreurs au lieu de renvoyer null (tests)
   */
  constructor(o = {}) {
    if (!o.publicKey || !KEY_RE.test(o.publicKey)) {
      throw new Error('EasyAd : clé publique invalide. Utilisez votre clé pk_live_… (ou pk_test_… pour essayer), jamais une clé sk_….');
    }
    if (o.subId != null && !SUB_RE.test(String(o.subId))) throw new Error('EasyAd : subId invalide (1 à 64 caractères : lettres, chiffres, . _ : @ -).');
    this.publicKey = o.publicKey;
    this.subId = o.subId != null ? String(o.subId) : 'app';
    this.baseUrl = String(o.baseUrl || DEFAULT_BASE_URL).replace(/\/+$/, '');
    this.timeoutMs = o.timeoutMs ?? 8000;
    this.storage = o.storage || null;
    this.platform = o.platform || 'mobile';
    this.fetch = o.fetch || globalThis.fetch;
    this.onError = o.onError || null;
    this.throwErrors = Boolean(o.throwErrors);
    this.isTest = o.publicKey.startsWith('pk_test_');
    this._visitor = null;
    this._pausedUntil = 0;
    this._viewed = new Set();
    /** Vrai entre un clic sur une annonce et le retour dans l'application (pas de publicité d'ouverture à ce moment-là). */
    this.leftForAd = false;
  }

  /** Identifiant anonyme de l'installation (gardé dans storage s'il est fourni). */
  async visitorId() {
    if (this._visitor) return this._visitor;
    let id = null;
    if (this.storage) {
      try { id = await this.storage.getItem('easyad:visitor'); } catch { /* stockage indisponible */ }
    }
    if (!id || !/^v_[0-9a-f]{32}$/.test(id)) {
      id = randomId();
      if (this.storage) { try { await this.storage.setItem('easyad:visitor', id); } catch { /* rien */ } }
    }
    this._visitor = id;
    return id;
  }

  async _call(method, path, { query, body } = {}) {
    const url = new URL(this.baseUrl + path);
    for (const [k, v] of Object.entries(query || {})) if (v != null && v !== '') url.searchParams.set(k, String(v));
    const ctrl = typeof AbortController !== 'undefined' ? new AbortController() : null;
    const timer = ctrl ? setTimeout(() => ctrl.abort(), this.timeoutMs) : null;
    try {
      const res = await this.fetch(url.toString(), {
        method,
        headers: {
          Authorization: `Bearer ${this.publicKey}`,
          Accept: 'application/json',
          ...(body ? { 'Content-Type': 'application/json' } : {}),
        },
        body: body ? JSON.stringify(body) : undefined,
        signal: ctrl?.signal,
      });
      let data = null;
      try { data = await res.json(); } catch { /* corps vide */ }
      if (res.status === 429) {
        const wait = Number(res.headers?.get?.('Retry-After')) || 60;
        this._pausedUntil = Date.now() + wait * 1000;
      }
      if (!res.ok) {
        const e = new Error(data?.message || `EasyAd : HTTP ${res.status}`);
        e.status = res.status; e.code = data?.error || null;
        throw e;
      }
      return data || {};
    } finally {
      if (timer) clearTimeout(timer);
    }
  }

  _fail(e) {
    if (this.onError) { try { this.onError(e); } catch { /* rien */ } }
    if (this.throwErrors) throw e;
    return null;
  }

  /**
   * Demande une annonce pour un emplacement. Renvoie null s'il n'y en a pas (ou en cas de problème).
   * @param {object} o
   * @param {string} o.zone           clé de l'emplacement (créé dans partners.easyyad.com)
   * @param {string} [o.language]     langue de l'appareil (fr, en-GB…)
   * @param {string} [o.country]      pays (code à 2 lettres), si vous le connaissez
   * @param {string[]} [o.exclude]    annonces déjà à l'écran, pour éviter les doublons
   * @param {string} [o.media]        « any » (par défaut), « image », « video » ou « no_video »
   * @param {string[]} [o.sizes]      tailles de bannière acceptées, par préférence (['320x50'])
   * @param {string} [o.subId]        remplace le subId du client pour cet appel
   */
  async fetchAd(o = {}) {
    try {
      if (!o.zone) throw new Error('EasyAd : zone manquante.');
      if (Date.now() < this._pausedUntil) return null;
      const data = await this._call('GET', '/reseller/ads', {
        query: {
          zone: o.zone,
          sub_id: o.subId || this.subId,
          visitor: await this.visitorId(),
          language: normalizeLanguage(o.language),
          country: o.country && /^[A-Za-z]{2}$/.test(o.country) ? o.country.toUpperCase() : undefined,
          exclude: Array.isArray(o.exclude) && o.exclude.length ? o.exclude.filter(Boolean).slice(0, 20).join(',') : undefined,
          media: MEDIA.includes(o.media) ? o.media : 'any',
          sizes: Array.isArray(o.sizes) && o.sizes.length ? o.sizes.filter((x) => /^\d{2,4}x\d{2,4}$/.test(x)).slice(0, 10).join(',') : undefined,
          user_agent: `EasyAdSDK-ReactNative/${VERSION} (${this.platform})`,
        },
      });
      return shapeAd(data.ad, data.test);
    } catch (e) {
      return this._fail(e);
    }
  }

  /**
   * L'annonce a été vue (au moins la moitié à l'écran pendant une seconde) : la vue compte, une seule fois.
   * Le composant EasyAdView s'en charge ; appelez-la vous-même seulement avec votre propre affichage.
   */
  async markViewed(adOrToken) {
    const token = typeof adOrToken === 'string' ? adOrToken : adOrToken?.token;
    if (!token || this._viewed.has(token)) return false;
    this._viewed.add(token);
    try {
      const data = await this._call('POST', '/reseller/views', { body: { token } });
      return Boolean(data.counted);
    } catch (e) {
      this._viewed.delete(token);
      return this._fail(e) ?? false;
    }
  }

  /** Vérifie la clé (renvoie true si l'API répond et accepte la clé). */
  async health() {
    try {
      await this._call('GET', '/reseller/ads', { query: { zone: '__health__', sub_id: this.subId } });
      return true;
    } catch (e) {
      return e.status === 404 || e.status === 422;     // clé acceptée, zone inconnue : tout va bien
    }
  }
}
