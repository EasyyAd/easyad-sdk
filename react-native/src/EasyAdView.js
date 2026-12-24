// Composants React Native. Écrits sans JSX (React.createElement) : aucun réglage Babel particulier n'est nécessaire.
import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { AppState, Dimensions, Image, Platform, Pressable, StyleSheet, Text, View } from 'react-native';
import { EasyAdClient } from './client.js';
import { Ctx, deviceLanguage, mediaFor, openAd, useEasyAdContext } from './context.js';
import { FullScreenController } from './fullscreen-logic.js';
import { AppOpenAd, FullScreenHost } from './FullScreenAd.js';
import { ViewTracker } from './visibility.js';

const h = React.createElement;

/**
 * Partage un client EasyAd avec tous les emplacements de l'application, et affiche les publicités plein écran.
 *  - video   : votre lecteur, reactNativeVideo(Video) ou expoVideo({ VideoView, useVideoPlayer }) ;
 *  - appOpen : { zone, … } pour une publicité à l'ouverture de l'application (options de useAppOpenAd).
 */
export function EasyAdProvider({ appId, packageName, testMode, publicKey, subId, storage, baseUrl, onError, children, client, video, appOpen }) {
  const c = useMemo(
    () => client || new EasyAdClient({ appId, packageName, testMode, publicKey, subId, storage, baseUrl, onError, platform: Platform.OS }),
    [client, appId, packageName, testMode, publicKey, subId, storage, baseUrl, onError],
  );
  const controller = useMemo(() => new FullScreenController(), []);
  // Le lecteur est fixé au premier rendu : l'écrire directement dans vos props ne relance rien
  const Video = useRef(video || null).current;
  const value = useMemo(() => ({ client: c, controller, Video }), [c, controller, Video]);
  return h(Ctx.Provider, { value }, children, h(FullScreenHost), appOpen?.zone ? h(AppOpenAd, appOpen) : null);
}

/**
 * Une annonce pour un emplacement : chargement, rafraîchissement, vue comptée et clic.
 * Pour afficher l'annonce avec votre propre design : utilisez ce crochet, posez viewRef sur votre conteneur
 * et appelez open() au toucher.
 */
export function useEasyAd(zone, { refreshSeconds = 60, language, country, exclude, enabled = true, media = 'any', sizes } = {}) {
  const { client, Video } = useEasyAdContext();
  const [ad, setAd] = useState(null);
  const [state, setState] = useState('loading');          // loading | ready | empty
  const viewRef = useRef(null);
  const tracker = useRef(null);
  const active = useRef(AppState.currentState !== 'background');
  const refresh = Math.max(30, Number(refreshSeconds) || 60);

  const load = useCallback(async () => {
    const next = await client.fetchAd({ zone, language: language || deviceLanguage(), country, exclude, sizes, media: mediaFor(media, Boolean(Video), client) });
    setAd(next);
    setState(next ? 'ready' : 'empty');
  }, [client, zone, language, country, exclude && exclude.join(','), media, sizes && sizes.join(','), Video]);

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

  const open = useCallback(() => openAd(client, ad), [client, ad]);

  return { ad, state, viewRef, open, reload: load };
}

const DEFAULT_THEME = {
  background: '#FFFFFF', text: '#16213F', muted: '#5E6A8A', accent: '#2563EB', accentText: '#FFFFFF',
  border: '#E1E8F6', radius: 14,
};

/** Vidéo dans la page : muette, jouée seulement au premier plan, remplacée par l'image si elle ne se lit pas. */
function InlineMedia({ ad, style }) {
  const { Video } = useEasyAdContext();
  const [failed, setFailed] = useState(false);
  const [active, setActive] = useState(true);
  const [muted, setMuted] = useState(true);
  useEffect(() => {
    const sub = AppState.addEventListener('change', (st) => setActive(st === 'active'));
    return () => sub.remove();
  }, []);
  if (ad.video && !ad.video.gif && Video && !failed) {
    return h(View, { style },
      h(Video, { uri: ad.video.url, start: ad.video.start, end: ad.video.end, muted, paused: !active, contain: false, style: StyleSheet.absoluteFill, onError: () => setFailed(true) }),
      h(Pressable, { onPress: () => setMuted((m) => !m), style: s.sound, hitSlop: 8, accessibilityRole: 'button', accessibilityState: { selected: !muted }, accessibilityLabel: 'Son / Sound', testID: 'easyad-sound' },
        h(Text, { style: s.soundText }, muted ? '🔇' : '🔊')));
  }
  const uri = ad.video?.gif ? ad.video.url : ad.imageUrl;
  return uri ? h(Image, { source: { uri }, style, resizeMode: 'cover' }) : null;
}

/** Taille du visuel de l'annonceur, réduite s'il dépasse la largeur de l'écran. */
function fit(creative) {
  const max = Dimensions.get('window').width;
  const k = Math.min(1, max / creative.width);
  return { width: Math.round(creative.width * k), height: Math.round(creative.height * k) };
}

/**
 * Emplacement prêt à l'emploi.
 * variant : « native » (image ou vidéo, titre, texte, bouton) ou « banner » (une ligne compacte).
 * media   : « any » (par défaut), « image » ou « video ». sizes : tailles de bannière acceptées (['320x50']) ; si
 *           l'annonceur a préparé un visuel à l'une d'elles, il est montré tel quel.
 * Sans annonce, rien n'est affiché (pas de cadre vide), sauf si vous passez placeholder.
 */
export function EasyAdView({ zone, variant = 'native', theme, style, refreshSeconds, language, country, media, sizes, placeholder = null, onAdLoaded, onNoFill, onPress, testID }) {
  const { ad, state, viewRef, open } = useEasyAd(zone, { refreshSeconds, language, country, sizes, media: media || (variant === 'banner' ? 'no_video' : 'any') });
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

  if (ad.creative) {
    const size = fit(ad.creative);
    return h(Pressable, { ref: viewRef, onPress: press, style: [{ width: size.width, alignSelf: 'center' }, style], accessibilityRole: 'link', accessibilityLabel: `${ad.label} : ${ad.title}`, testID },
      h(Image, { source: { uri: ad.creative.url }, style: size, resizeMode: 'contain' }), label);
  }
  if (variant === 'banner') {
    return h(Pressable, { ref: viewRef, onPress: press, style: [box, s.row], accessibilityRole: 'link', accessibilityLabel: `${ad.label} : ${ad.title}`, testID },
      ad.imageUrl || ad.app?.iconUrl ? h(Image, { source: { uri: ad.imageUrl || ad.app.iconUrl }, style: [s.thumb, { borderRadius: t.radius - 6 }] }) : null,
      h(View, { style: s.flex },
        label,
        h(Text, { style: [s.title, { color: t.text }], numberOfLines: 1 }, ad.title),
        ad.body ? h(Text, { style: [s.body, { color: t.muted }], numberOfLines: 1 }, ad.body) : null),
      cta);
  }
  return h(Pressable, { ref: viewRef, onPress: press, style: box, accessibilityRole: 'link', accessibilityLabel: `${ad.label} : ${ad.title}`, testID },
    ad.imageUrl || ad.video ? h(InlineMedia, { key: ad.token, ad, style: [s.image, { borderTopLeftRadius: t.radius, borderTopRightRadius: t.radius }] }) : null,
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
  image: { width: '100%', aspectRatio: 1.91, overflow: 'hidden', backgroundColor: '#0B1220' },
  sound: { position: 'absolute', right: 8, bottom: 8, width: 36, height: 36, borderRadius: 18, alignItems: 'center', justifyContent: 'center', backgroundColor: 'rgba(11,18,32,0.6)' },
  soundText: { fontSize: 15, color: '#FFFFFF' },
  pad: { padding: 12 },
  label: { fontSize: 11, fontWeight: '600', marginBottom: 2 },
  title: { fontSize: 15, fontWeight: '700' },
  body: { fontSize: 13, marginTop: 2 },
  ctaRow: { flexDirection: 'row', marginTop: 10 },
  cta: { paddingHorizontal: 14, paddingVertical: 8 },
  ctaText: { fontSize: 13, fontWeight: '700' },
});
