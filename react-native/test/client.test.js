import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { EasyAdClient, normalizeLanguage } from '../src/client.js';
import { ViewTracker, visibleRatio } from '../src/visibility.js';

const AD = { id: 'ad_1', token: 'a'.repeat(32), label: 'Annonce', format: 'native', title: 'Wave', body: 'Envoyez de l’argent', image_url: 'https://cdn.easyyad.com/x.webp', cta: 'Découvrir', click_url: 'https://go.easyyad.com/r/abc', expires_at: '2030-01-01T00:00:00Z' };

function fakeFetch(handler) {
  const calls = [];
  const fn = async (url, init) => {
    calls.push({ url: new URL(url), init });
    const { status = 200, body = {}, headers = {} } = (await handler(new URL(url), init)) || {};
    return { ok: status >= 200 && status < 300, status, json: async () => body, headers: { get: (k) => headers[k] ?? null } };
  };
  fn.calls = calls;
  return fn;
}

test('refuse une clé secrète ou invalide', () => {
  assert.throws(() => new EasyAdClient({ publicKey: 'sk_live_abcdefgh123' }), /clé publique/);
  assert.throws(() => new EasyAdClient({ publicKey: 'pk_live_abcdefgh123', subId: 'é' }), /subId/);
  assert.equal(new EasyAdClient({ publicKey: 'pk_test_abcdefgh123' }).isTest, true);
});

test('demande une annonce avec la zone, le sous-identifiant, la langue et un visiteur anonyme stable', async () => {
  const fetch = fakeFetch(() => ({ body: { ad: AD } }));
  const store = new Map();
  const storage = { getItem: async (k) => store.get(k) ?? null, setItem: async (k, v) => { store.set(k, v); } };
  const c = new EasyAdClient({ publicKey: 'pk_live_abcdefgh123', subId: 'user-42', fetch, storage, platform: 'android' });
  const ad = await c.fetchAd({ zone: 'feed', language: 'fr_ci', country: 'ci', exclude: ['ad_9'] });
  assert.equal(ad.title, 'Wave');
  assert.equal(ad.clickUrl, 'https://go.easyyad.com/r/abc');
  assert.equal(ad.imageUrl, 'https://cdn.easyyad.com/x.webp');
  const { url, init } = fetch.calls[0];
  assert.equal(url.pathname, '/api/v1/reseller/ads');
  assert.equal(url.searchParams.get('zone'), 'feed');
  assert.equal(url.searchParams.get('sub_id'), 'user-42');
  assert.equal(url.searchParams.get('language'), 'fr-CI');
  assert.equal(url.searchParams.get('country'), 'CI');
  assert.equal(url.searchParams.get('exclude'), 'ad_9');
  assert.match(url.searchParams.get('user_agent'), /^EasyAdSDK-ReactNative\/1\.4\.0 \(android\)$/);
  assert.match(url.searchParams.get('visitor'), /^v_[0-9a-f]{32}$/);
  assert.equal(init.headers.Authorization, 'Bearer pk_live_abcdefgh123');

  // Même identifiant d'installation au prochain lancement (stockage)
  const c2 = new EasyAdClient({ publicKey: 'pk_live_abcdefgh123', fetch, storage });
  await c2.fetchAd({ zone: 'feed' });
  assert.equal(fetch.calls[1].url.searchParams.get('visitor'), url.searchParams.get('visitor'));
});

test('pas d’annonce, panne ou réponse invalide : null, jamais d’exception', async () => {
  const errors = [];
  for (const handler of [
    () => ({ body: { ad: null, reason: 'no_fill' } }),
    () => ({ status: 500, body: { message: 'boom' } }),
    () => { throw new Error('réseau'); },
    () => ({ body: { ad: { ...AD, click_url: 'http://insecure' } } }),
  ]) {
    const c = new EasyAdClient({ publicKey: 'pk_live_abcdefgh123', fetch: fakeFetch(handler), onError: (e) => errors.push(e) });
    assert.equal(await c.fetchAd({ zone: 'feed' }), null);
  }
  assert.equal(errors.length, 2);
  assert.equal(await new EasyAdClient({ publicKey: 'pk_live_abcdefgh123', fetch: fakeFetch(() => ({})) }).fetchAd({}), null);
});

test('trop de demandes : le client attend le délai indiqué', async () => {
  const fetch = fakeFetch(() => ({ status: 429, body: {}, headers: { 'Retry-After': '120' } }));
  const c = new EasyAdClient({ publicKey: 'pk_live_abcdefgh123', fetch });
  assert.equal(await c.fetchAd({ zone: 'feed' }), null);
  assert.equal(await c.fetchAd({ zone: 'feed' }), null);
  assert.equal(fetch.calls.length, 1);
});

test('une vue n’est envoyée qu’une fois par annonce', async () => {
  const fetch = fakeFetch((url) => (url.pathname.endsWith('/views') ? { body: { counted: true } } : { body: { ad: AD } }));
  const c = new EasyAdClient({ publicKey: 'pk_live_abcdefgh123', fetch });
  const ad = await c.fetchAd({ zone: 'feed' });
  assert.equal(await c.markViewed(ad), true);
  assert.equal(await c.markViewed(ad), false);
  const views = fetch.calls.filter((x) => x.url.pathname.endsWith('/views'));
  assert.equal(views.length, 1);
  assert.deepEqual(JSON.parse(views[0].init.body), { token: AD.token });
});

test('clé de test : l’annonce factice est reconnue', async () => {
  const fetch = fakeFetch(() => ({ body: { ad: { ...AD, token: 'test_' + 'b'.repeat(27) }, test: true } }));
  const ad = await new EasyAdClient({ publicKey: 'pk_test_abcdefgh123', fetch }).fetchAd({ zone: 'feed' });
  assert.equal(ad.isTest, true);
});

test('règle de visibilité : la moitié à l’écran pendant une seconde, application au premier plan', () => {
  const screen = { width: 400, height: 800 };
  assert.equal(visibleRatio({ x: 0, y: 700, width: 400, height: 200 }, screen), 0.5);
  assert.equal(visibleRatio({ x: 0, y: 900, width: 400, height: 200 }, screen), 0);
  let n = 0;
  const t = new ViewTracker(() => { n++; });
  const r = { x: 0, y: 100, width: 400, height: 200 };
  t.sample(r, screen, 0); t.sample(r, screen, 600);
  t.sample(r, screen, 900, false);                       // application en arrière-plan : on recommence
  t.sample(r, screen, 1000); t.sample(r, screen, 1900);
  assert.equal(n, 0);
  t.sample(r, screen, 2000); t.sample(r, screen, 5000);
  assert.equal(n, 1);
});

test('langue normalisée', () => {
  assert.equal(normalizeLanguage('fr_FR'), 'fr-FR');
  assert.equal(normalizeLanguage('EN'), 'en');
  assert.equal(normalizeLanguage(''), undefined);
});

test('les composants se chargent sans erreur de syntaxe', () => {
  for (const f of ['src/EasyAdView.js', 'src/index.js']) {
    const r = spawnSync(process.execPath, ['--check', f]);
    assert.equal(r.status, 0, String(r.stderr));
  }
});

test('les liens écrits par l’annonceur s’affichent avec leur texte d’origine', async () => {
  const body = 'Inscrivez-vous sur https://go.easyyad.com/r/xyz dès maintenant';
  const fetch = fakeFetch(() => ({ body: { ad: { ...AD, body, body_links: [{ text: 'wave.com', url: 'https://go.easyyad.com/r/xyz' }] } } }));
  const ad = await new EasyAdClient({ publicKey: 'pk_live_abcdefgh123', fetch }).fetchAd({ zone: 'feed' });
  assert.equal(ad.body, 'Inscrivez-vous sur wave.com dès maintenant');
});

test('identifiant d’application : ses propres adresses, le nom de package, et les refus signalés', async () => {
  const appId = 'ea-app-abcdefghij0123456789';
  let body = { ad: { ...AD, settings: { ads_count: 2, close_after_seconds: 0 }, app: { store: 'google_play', name: 'Wave', icon: 'http://non-securise/i.png', rating: 4.6 } } };
  const fetch = fakeFetch((u) => ({ body: u.pathname.endsWith('/views') ? { counted: true } : body }));
  const errors = [];
  const c = new EasyAdClient({ appId, packageName: 'com.exemple.app', testMode: true, fetch, onError: (e) => errors.push(e.code) });
  const ad = await c.fetchAd({ zone: 'z' });
  const { url, init } = fetch.calls[0];
  assert.ok(url.pathname.endsWith('/app/ads'));
  assert.equal(init.headers['X-EasyAd-App'], appId);
  assert.equal(init.headers.Authorization, undefined);
  assert.equal(url.searchParams.get('package'), 'com.exemple.app');
  assert.equal(url.searchParams.get('test'), '1');
  assert.equal(url.searchParams.has('sub_id'), false);
  assert.deepEqual([ad.adsInRow, ad.closeAfter, ad.app.name, ad.app.iconUrl, ad.app.rating], [2, 0, 'Wave', null, 4.6]);
  assert.equal(await c.markViewed(ad), true);
  assert.ok(fetch.calls[1].url.pathname.endsWith('/app/views'));
  body = { ad: null, reason: 'app_mismatch', message: 'Mauvais package' };
  assert.equal(await c.fetchAd({ zone: 'z' }), null);
  body = { ad: null, reason: 'no_fill' };
  assert.equal(await c.fetchAd({ zone: 'z' }), null);
  assert.deepEqual(errors, ['app_mismatch']);
  assert.throws(() => new EasyAdClient({}), /appId/);
  assert.throws(() => new EasyAdClient({ appId, publicKey: 'pk_live_abcdefgh123' }), /pas les deux/);
  assert.throws(() => new EasyAdClient({ appId: 'com.exemple.app' }), /identifiant/);
});
