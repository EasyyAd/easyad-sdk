import test from 'node:test';
import assert from 'node:assert/strict';
import { Rotation } from '../src/visibility.js';
import { EasyAdClient } from '../src/client.js';

/** Secondes à l'écran avant que l'annonce ait fait son temps (mesure chaque seconde). */
function due(r, from = 0, visible = () => true) {
  for (let t = 0; t <= 1000; t++) if (r.sample(visible(t), from + t * 1000)) return t;
  return null;
}

test('rotation : délai donné par EasyAd, allongé ou coupé par l’application, jamais raccourci', () => {
  assert.equal(due(new Rotation(45)), 45);
  assert.equal(due(new Rotation(45, 30)), 45);
  assert.equal(due(new Rotation(45, 90)), 90);
  assert.equal(due(new Rotation(45, 0)), null);
  assert.equal(due(new Rotation(45, false)), null);
  assert.equal(due(new Rotation(null)), null);
});

test('rotation : seul le temps à l’écran compte', () => {
  assert.equal(due(new Rotation(40), 0, (t) => t < 20 || t >= 100), 121);
  const r = new Rotation(40);
  r.sample(true, 0);
  assert.equal(r.sample(true, 3600e3), false, 'un minuteur gelé en arrière-plan ne fait pas tourner au retour');
});

test('rotation : sans autre annonce, on redemande de moins en moins souvent', () => {
  const r = new Rotation(40);
  const steps = [];
  for (let i = 0; i < 5; i++) { steps.push(due(r, i * 1e7)); r.missed(); r.sample(false); }
  assert.deepEqual(steps, [40, 80, 160, 300, 300]);
});

test('rotation : paramètres envoyés et délai lu', async () => {
  const urls = [];
  let body = { refresh_seconds: 45 };
  const fetch = async (u) => {
    urls.push(new URL(u));
    return { ok: true, status: 200, headers: { get: () => null }, json: async () => ({ ad: { id: 'a', token: 'x'.repeat(32), click_url: 'https://go.easyyad.com/r/a', ...body } }) };
  };
  const c = new EasyAdClient({ publicKey: 'pk_live_abcdefgh123', fetch });
  assert.equal((await c.fetchAd({ zone: 'z', rotation: true, exclude: ['a'] })).refreshSeconds, 45);
  assert.equal(urls[0].searchParams.get('rotation'), '1');
  body = { refresh_seconds: null };
  assert.equal((await c.fetchAd({ zone: 'z' })).refreshSeconds, null);
  assert.equal(urls[1].searchParams.has('rotation'), false);
  body = {};
  assert.equal((await c.fetchAd({ zone: 'z' })).refreshSeconds, 60);
});
