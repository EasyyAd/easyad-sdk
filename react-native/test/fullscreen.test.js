import test from 'node:test';
import assert from 'node:assert/strict';
import { EasyAdClient } from '../src/client.js';
import { AppOpenPolicy, adsInRow, closeDelay, closestSource, FullScreenController, waitSecond } from '../src/fullscreen-logic.js';

const memory = () => { const m = new Map(); return { getItem: async (k) => m.get(k) ?? null, setItem: async (k, v) => { m.set(k, v); }, m }; };
const clock = (t = 1_000_000) => { const now = () => now.t; now.t = t; return now; };
const MIN = 60e3;

test('média et tailles demandés, vidéo et visuel reçus', async () => {
  let url;
  const raw = { token: 'a'.repeat(32), click_url: 'https://go.easyyad.com/r/a', title: 'T', image_url: 'http://pas-sur/x.png',
    video: { url: 'https://cdn/v.mp4', gif: false, start: 2.5, end: 12.5 }, creative: { url: 'https://cdn/b.gif', w: 320, h: 50 } };
  const c = new EasyAdClient({ publicKey: 'pk_live_abcdefgh123', fetch: async (u) => { url = new URL(u); return { ok: true, status: 200, json: async () => ({ ad: raw }) }; } });
  const ad = await c.fetchAd({ zone: 'z', media: 'video', sizes: ['320x50', 'nimporte', '300x250'] });
  assert.equal(url.searchParams.get('media'), 'video');
  assert.equal(url.searchParams.get('sizes'), '320x50,300x250');
  assert.deepEqual(ad.video, { url: 'https://cdn/v.mp4', gif: false, start: 2.5, end: 12.5, sound: false, sources: [] });
  assert.deepEqual(ad.creative, { url: 'https://cdn/b.gif', width: 320, height: 50 });
  assert.equal(ad.imageUrl, null);
  raw.video = { url: 'http://cdn/v.mp4' }; raw.creative = { url: 'https://cdn/b.gif', w: 0, h: 50 };
  const b = await c.fetchAd({ zone: 'z', media: 'autre' });
  assert.equal(url.searchParams.get('media'), 'any');
  assert.equal(b.video, null);
  assert.equal(b.creative, null);
});

test('délai de fermeture borné', () => {
  assert.deepEqual([undefined, null, 'x', -3, 0, 7.4, 99].map(closeDelay), [5, 5, 5, 0, 0, 7, 15]);
});

test('une seule publicité plein écran à la fois, espacée, et la promesse se termine à la fermeture', async () => {
  const now = clock();
  const c = new FullScreenController({ now });
  assert.equal((await c.present({ token: 'a' })).reason, 'no_provider');
  c.mounted = 1;
  assert.equal((await c.present(null)).reason, 'not_ready');
  const seen = [];
  c.subscribe((x) => seen.push(x?.ad.token ?? null));
  const p = c.present({ token: 'a' });
  assert.equal((await c.present({ token: 'b' })).reason, 'busy');
  c.clicked();
  c.close();
  assert.deepEqual(await p, { shown: true, clicked: true, reason: null });
  assert.deepEqual(seen, ['a', null]);
  assert.equal((await c.present({ token: 'c' })).reason, 'too_soon');
  now.t += 31_000;
  assert.equal(c.refusal(), null);
});

test('ouverture : pas au premier lancement, intervalle gardé entre deux lancements', async () => {
  const storage = memory(); const now = clock();
  let p = new AppOpenPolicy({ storage, now, minIntervalMinutes: 60 });
  await p.launch();
  assert.equal(p.coldStart(), false);
  p = new AppOpenPolicy({ storage, now, minIntervalMinutes: 60 });
  await p.launch();
  assert.equal(p.coldStart(), true);
  await p.shown();
  now.t += 59 * MIN;
  p = new AppOpenPolicy({ storage, now, minIntervalMinutes: 60 });
  await p.launch();
  assert.equal(p.coldStart(), false);
  now.t += 2 * MIN;
  assert.equal(p.coldStart(), true);
});

test('retour au premier plan : après une vraie absence, jamais au retour d’une annonce', async () => {
  const now = clock();
  const p = new AppOpenPolicy({ now });
  await p.launch();
  assert.equal(p.resume(), false);
  p.background(); now.t += 5000;
  assert.equal(p.resume(), false);
  p.background(); now.t += 40_000;
  assert.equal(p.resume({ fromAd: true }), false);
  p.background(); now.t += 40_000;
  assert.equal(p.resume(), true);
});

test('stockage en panne ou abîmé : rien ne casse', async () => {
  const bad = new AppOpenPolicy({ storage: { getItem: async () => 'pas du json', setItem: async () => { throw new Error('plein'); } }, skipFirstLaunches: 0 });
  await bad.launch();
  assert.equal(bad.coldStart(), true);
  await bad.shown();
  assert.equal(bad.coldStart(), false);
});

test('annonces à la suite : le code, puis la zone, puis une seule', () => {
  assert.equal(adsInRow(undefined, { adsInRow: 2 }), 2);
  assert.equal(adsInRow(1, { adsInRow: 2 }), 1);
  assert.equal(adsInRow(undefined, { adsInRow: null }), 1);
  assert.equal(adsInRow(9, null), 2);
});

test('formes : la vidéo la plus proche de l\'écran, le son prévu, et la vue au prix de l\'image si la vidéo n\'a pas pu être lue', async () => {
  const calls = [];
  const fetch = async (u, o) => {
    calls.push({ url: new URL(u), body: o.body && JSON.parse(o.body) });
    return { ok: true, status: 200, headers: { get: () => null }, json: async () => (o.method === 'POST' ? { counted: true } : { ad: {
      id: 'a', token: 't'.repeat(32), click_url: 'https://go/x', title: 'T', body: 'B', image_url: 'https://cdn/i.jpg',
      image_sources: [{ url: 'https://cdn/i916.jpg', ratio: '9:16', w: 1080, h: 1920 }, { url: 'http://non', ratio: '1:1', w: 1, h: 1 }],
      video: { url: 'https://cdn/v.mp4', gif: false, start: 0, end: 45, sound: true, sources: [{ url: 'https://cdn/v916.mp4', ratio: '9:16', w: 720, h: 1280 }, { url: 'https://cdn/v11.mp4', ratio: '1:1', w: 720, h: 720 }] } } }) };
  };
  const c = new EasyAdClient({ appId: 'ea-app-abcdefghij0123456789', fetch });
  const ad = await c.fetchAd({ zone: 'z', city: ' Bouaké ' });
  assert.equal(calls[0].url.searchParams.get('city'), 'Bouaké');
  assert.equal(ad.video.sound, true);
  assert.equal(ad.imageSources.length, 1);
  assert.equal(closestSource(ad.video.sources, 390, 844).url, 'https://cdn/v916.mp4');
  assert.equal(closestSource(ad.video.sources, 844, 390), null);                 // aucune forme large : la vidéo d'origine
  await c.markViewed(ad, { shown: 'image' });
  assert.equal(calls.at(-1).body.shown, 'image');
});

test('deuxième annonce encore en route : attendue, jamais plus longtemps que prévu, et une panne ne bloque rien', async () => {
  let b = null;
  await waitSecond(new Promise((r) => { setTimeout(() => { b = 'ok'; r(); }, 30); }));
  assert.equal(b, 'ok');
  const t0 = Date.now();
  await waitSecond(new Promise(() => {}), 60);
  assert.ok(Date.now() - t0 < 500);
  await waitSecond(Promise.reject(new Error('réseau')));
  await waitSecond(undefined);
});
