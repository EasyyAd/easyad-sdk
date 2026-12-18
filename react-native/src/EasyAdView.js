// Composants React Native. Écrits sans JSX (React.createElement) : aucun réglage Babel particulier n'est nécessaire.
import React, { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState } from 'react';
import { AppState, Dimensions, Image, Linking, Platform, Pressable, StyleSheet, Text, View } from 'react-native';
import { EasyAdClient } from './client.js';
import { ViewTracker } from './visibility.js';

const h = React.createElement;
const Ctx = createContext(null);

/** Partage un client EasyAd avec tous les emplacements de l'application. */
export function EasyAdProvider({ publicKey, subId, storage, baseUrl, onError, children, client }) {
  const value = useMemo(
    () => client || new EasyAdClient({ publicKey, subId, storage, baseUrl, onError, platform: Platform.OS }),
    [client, publicKey, subId, storage, baseUrl, onError],
  );
  return h(Ctx.Provider, { value }, children);
}

export function useEasyAdClient() {
  const c = useContext(Ctx);
  if (!c) throw new Error('EasyAd : placez vos emplacements dans <EasyAdProvider publicKey="pk_live_…">.');
  return c;
}

function deviceLanguage() {
  try { return Intl.DateTimeFormat().resolvedOptions().locale; } catch { return undefined; }
}

/**
 * Une annonce pour un emplacement : chargement, rafraîchissement, vue comptée et clic.
 * Pour afficher l'annonce avec votre propre design : utilisez ce crochet, posez viewRef sur votre conteneur
 * et appelez open() au toucher.
 */
export function useEasyAd(zone, { refreshSeconds = 60, language, country, exclude, enabled = true } = {}) {
  const client = useEasyAdClient();
  const [ad, setAd] = useState(null);
  const [state, setState] = useState('loading');          // loading | ready | empty
  const viewRef = useRef(null);
  const tracker = useRef(null);
  const active = useRef(AppState.currentState !== 'background');
  const refresh = Math.max(30, Number(refreshSeconds) || 60);

  const load = useCallback(async () => {
    const next = await client.fetchAd({ zone, language: language || deviceLanguage(), country, exclude });
    setAd(next);
    setState(next ? 'ready' : 'empty');
  }, [client, zone, language, country, exclude && exclude.join(',')]);

  useEffect(() => {
    if (!enabled) return undefined;
    load();
    const t = setInterval(() => { if (active.current) load(); }, refresh * 1000);
    const sub = AppState.addEventListener('change', (s) => { active.current = s === 'active'; });
    return () => { clearInterval(t); sub.remove(); };
  }, [load, refresh, enabled]);

  // Vue comptée : la moitié de l'annonce à l'écran pendant une seconde, application au premier plan
  useEffect(() => {
    if (!ad) return undefined;
    tracker.current = new ViewTracker(() => client.markViewed(ad));
    const t = setInterval(() => {
      const node = viewRef.current;
      if (!node || typeof node.measureInWindow !== 'function' || tracker.current.done) return;
      node.measureInWindow((x, y, width, height) => {
        tracker.current?.sample({ x, y, width, height }, Dimensions.get('window'), Date.now(), active.current);
      });
    }, 250);
    return () => clearInterval(t);
  }, [ad, client]);

  const open = useCallback(() => {
    if (ad?.clickUrl) Linking.openURL(ad.clickUrl).catch(() => {});
  }, [ad]);

  return { ad, state, viewRef, open, reload: load };
}

const DEFAULT_THEME = {
  background: '#FFFFFF', text: '#16213F', muted: '#5E6A8A', accent: '#2563EB', accentText: '#FFFFFF',
  border: '#E1E8F6', radius: 14,
};

/**
 * Emplacement prêt à l'emploi.
 * variant : « native » (image, titre, texte, bouton) ou « banner » (une ligne compacte).
 * Sans annonce, rien n'est affiché (pas de cadre vide), sauf si vous passez placeholder.
 */
export function EasyAdView({ zone, variant = 'native', theme, style, refreshSeconds, language, country, placeholder = null, onAdLoaded, onNoFill, onPress, testID }) {
  const { ad, state, viewRef, open } = useEasyAd(zone, { refreshSeconds, language, country });
  const t = { ...DEFAULT_THEME, ...(theme || {}) };

  useEffect(() => {
    if (state === 'ready' && ad) onAdLoaded?.(ad);
    if (state === 'empty') onNoFill?.();
  }, [state, ad]);

  if (!ad) return state === 'empty' ? placeholder : null;
  const press = () => { onPress?.(ad); open(); };
  const label = h(Text, { style: [s.label, { color: t.muted }] }, `${ad.label} · EasyAd${ad.isTest ? ' · test' : ''}`);
  const cta = ad.cta ? h(View, { style: [s.cta, { backgroundColor: t.accent, borderRadius: t.radius - 4 }] }, h(Text, { style: [s.ctaText, { color: t.accentText }], numberOfLines: 1 }, ad.cta)) : null;
  const box = [s.box, { backgroundColor: t.background, borderColor: t.border, borderRadius: t.radius }, style];

  if (variant === 'banner') {
    return h(Pressable, { ref: viewRef, onPress: press, style: [box, s.row], accessibilityRole: 'link', accessibilityLabel: `${ad.label} : ${ad.title}`, testID },
      ad.imageUrl ? h(Image, { source: { uri: ad.imageUrl }, style: [s.thumb, { borderRadius: t.radius - 6 }] }) : null,
      h(View, { style: s.flex },
        label,
        h(Text, { style: [s.title, { color: t.text }], numberOfLines: 1 }, ad.title),
        ad.body ? h(Text, { style: [s.body, { color: t.muted }], numberOfLines: 1 }, ad.body) : null),
      cta);
  }
  return h(Pressable, { ref: viewRef, onPress: press, style: box, accessibilityRole: 'link', accessibilityLabel: `${ad.label} : ${ad.title}`, testID },
    ad.imageUrl ? h(Image, { source: { uri: ad.imageUrl }, style: [s.image, { borderTopLeftRadius: t.radius, borderTopRightRadius: t.radius }], resizeMode: 'cover' }) : null,
    h(View, { style: s.pad },
      label,
      h(Text, { style: [s.title, { color: t.text }], numberOfLines: 2 }, ad.title),
      ad.body ? h(Text, { style: [s.body, { color: t.muted }], numberOfLines: 3 }, ad.body) : null,
      cta ? h(View, { style: s.ctaRow }, cta) : null));
}

const s = StyleSheet.create({
  box: { borderWidth: StyleSheet.hairlineWidth, overflow: 'hidden' },
  row: { flexDirection: 'row', alignItems: 'center', padding: 10, gap: 10 },
  flex: { flex: 1, minWidth: 0 },
  thumb: { width: 48, height: 48 },
  image: { width: '100%', aspectRatio: 1.91 },
  pad: { padding: 12 },
  label: { fontSize: 11, fontWeight: '600', marginBottom: 2 },
  title: { fontSize: 15, fontWeight: '700' },
  body: { fontSize: 13, marginTop: 2 },
  ctaRow: { flexDirection: 'row', marginTop: 10 },
  cta: { paddingHorizontal: 14, paddingVertical: 8 },
  ctaText: { fontSize: 13, fontWeight: '700' },
});
