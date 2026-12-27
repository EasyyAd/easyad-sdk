// Composants React Native. Écrits sans JSX (React.createElement) : aucun réglage Babel particulier n'est nécessaire.
import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { AppState, Dimensions, Image, Platform, Pressable, StyleSheet, Text, View } from 'react-native';
import { EasyAdClient } from './client.js';
import { Ctx, deviceLanguage, mediaFor, openAd, useEasyAdContext } from './context.js';
import { detectPlayer } from './video.js';
import { closestSource, FullScreenController } from './fullscreen-logic.js';
import { AppOpenAd, FullScreenHost } from './FullScreenAd.js';
import { MIN_RATIO, Rotation, rotationOff, ViewTracker, visibleRatio } from './visibility.js';
import { Icon } from './icons.js';

const h = React.createElement;

/** Attend l'image de l'annonce suivante (5 secondes au plus) : pas de cadre vide au changement. */
function ready(ad) {
  const uri = ad.creative?.url || (ad.video ? null : ad.imageUrl);
  if (!uri || typeof Image.prefetch !== 'function') return Promise.resolve();
  return Promise.race([Promise.resolve(Image.prefetch(uri)).catch(() => {}), new Promise((res) => { setTimeout(res, 5000); })]);
}

/**
 * Partage un client EasyAd avec tous les emplacements de l'application, et affiche les publicités plein écran.
 *  - video   : facultatif si expo-video ou react-native-video est installé (branché tout seul). Sinon votre lecteur, reactNativeVideo(Video) ou expoVideo({ VideoView, useVideoPlayer }) ;
 *  - appOpen : { zone, … } pour une publicité à l'ouverture de l'application (options de useAppOpenAd).
 */
export function EasyAdProvider({ appId, packageName, testMode, publicKey, subId, storage, baseUrl, onError, children, client, video, appOpen }) {
  const c = useMemo(
    () => client || new EasyAdClient({ appId, packageName, testMode, publicKey, subId, storage, baseUrl, onError, platform: Platform.OS }),
    [client, appId, packageName, testMode, publicKey, subId, storage, baseUrl, onError],
  );
  const controller = useMemo(() => new FullScreenController(), []);
  // Le lecteur est fixé au premier rendu : l'écrire directement dans vos props ne relance rien
  const found = useRef(undefined);
  if (found.current === undefined) found.current = video === undefined ? detectPlayer() : video || null;
  const Video = found.current;
  const value = useMemo(() => ({ client: c, controller, Video }), [c, controller, Video]);
  return h(Ctx.Provider, { value }, children, h(FullScreenHost), appOpen?.zone ? h(AppOpenAd, appOpen) : null);
}

/**
 * Une annonce pour un emplacement : chargement, rotation, vue comptée et clic.
 * Rotation : EasyAd choisit le délai (40 à 60 s selon l'annonce). refreshSeconds l'allonge, 0 la coupe ; active: false
 * la met en pause (écran recouvert par un autre : passez useIsFocused() de React Navigation).
 * Pour afficher l'annonce avec votre propre design : utilisez ce crochet, posez viewRef sur votre conteneur
 * et appelez open() au toucher.
 */
export function useEasyAd(zone, { refreshSeconds, language, country, city, exclude, enabled = true, active: onScreen = true, media = 'any', sizes } = {}) {
  const { client, Video } = useEasyAdContext();
  const [ad, setAd] = useState(null);
  const [state, setState] = useState('loading');          // loading | ready | empty
  const viewRef = useRef(null);
  const foreground = useRef(AppState.currentState !== 'background');
  const shown = useRef(onScreen);
  shown.current = onScreen;
  const turn = useRef(0);                                 // une réponse arrivée trop tard est ignorée

  const ask = useCallback((more) => client.fetchAd({
    zone, language: language || deviceLanguage(), country, city, sizes, media: mediaFor(media, Boolean(Video), client), ...more,
    exclude: [...(more?.exclude || []), ...(exclude || [])],
  }), [client, zone, language, country, city, exclude && exclude.join(','), media, sizes && sizes.join(','), Video]);

  const load = useCallback(async () => {
    const mine = ++turn.current;
    const next = await ask();
    if (mine !== turn.current) return;
    setAd(next);
    setState(next ? 'ready' : 'empty');
  }, [ask]);

  useEffect(() => {
    const sub = AppState.addEventListener('change', (s) => { foreground.current = s === 'active'; });
    return () => sub.remove();
  }, []);

  useEffect(() => {
    if (!enabled) return undefined;
    load();
    return () => { turn.current++; };
  }, [load, enabled]);

  // Emplacement vide : nouvel essai chaque minute, application au premier plan
  useEffect(() => {
    if (!enabled || state !== 'empty' || rotationOff(refreshSeconds)) return undefined;
    const t = setInterval(() => { if (foreground.current && shown.current) load(); }, 60000);
    return () => clearInterval(t);
  }, [state, load, enabled, refreshSeconds]);

  // Vue comptée (la moitié de l'annonce à l'écran pendant une seconde), puis rotation après le délai donné par EasyAd :
  // seul compte le temps où l'annonce est vraiment à l'écran, application au premier plan
  useEffect(() => {
    if (!ad || !enabled) return undefined;
    const tracker = new ViewTracker(() => client.markViewed(ad));
    const rotation = new Rotation(ad.refreshSeconds, refreshSeconds);
    let busy = false;
    let stopped = false;

    const rotate = async () => {
      busy = true;
      const mine = ++turn.current;
      const next = await ask({ rotation: true, exclude: ad.id ? [ad.id] : [] });
      if (stopped || mine !== turn.current) return;
      if (!next) { rotation.missed(); busy = false; return; }      // rien de neuf : l'annonce en place reste
      await ready(next);
      if (stopped || mine !== turn.current) return;
      setAd(next);
      setState('ready');
    };
    const sample = (rect) => {
      if (stopped) return;
      const screen = Dimensions.get('window');
      const live = foreground.current && shown.current;
      if (rect) tracker.sample(rect, screen, Date.now(), live);
      // Conteneur sans mesure (votre propre affichage sans viewRef) : on se fie au premier plan
      if (rotation.sample(live && (!rect || visibleRatio(rect, screen) >= MIN_RATIO), Date.now()) && !busy) rotate();
    };
    let n = 0;
    const t = setInterval(() => {
      if (tracker.done && n++ % 4) return;                         // vue comptée : une mesure par seconde suffit
      const node = viewRef.current;
      if (node && typeof node.measureInWindow === 'function') node.measureInWindow((x, y, width, height) => sample({ x, y, width, height }));
      else sample(null);
    }, 250);
    return () => { stopped = true; clearInterval(t); };
  }, [ad, client, ask, enabled, refreshSeconds]);

  const open = useCallback(() => openAd(client, ad), [client, ad]);

  return { ad, state, viewRef, open, reload: load };
}

const DEFAULT_THEME = {
  background: '#FFFFFF', text: '#16213F', muted: '#5E6A8A', accent: '#2563EB', accentText: '#FFFFFF',
  border: '#E1E8F6', radius: 14,
};

/** Vidéo dans la page : muette, jouée seulement au premier plan, remplacée par l'image si elle ne se lit pas. */
function InlineMedia({ ad, style }) {
  const { client, Video } = useEasyAdContext();
  const [failed, setFailed] = useState(false);
  const [active, setActive] = useState(true);
  const [muted, setMuted] = useState(true);
  useEffect(() => {
    const sub = AppState.addEventListener('change', (st) => setActive(st === 'active'));
    return () => sub.remove();
  }, []);
  if (ad.video && !ad.video.gif && Video && !failed) {
    return h(View, { style },
      h(Video, { uri: closestSource(ad.video.sources, 1.91, 1)?.url || ad.video.url, start: ad.video.start, end: ad.video.end, muted, paused: !active, contain: false, style: StyleSheet.absoluteFill, onError: () => { client.videoFailed(ad); setFailed(true); } }),
      h(Pressable, { onPress: () => setMuted((m) => !m), style: s.sound, hitSlop: 8, accessibilityRole: 'button', accessibilityState: { selected: !muted }, accessibilityLabel: 'Son / Sound', testID: 'easyad-sound' },
        h(Icon, { name: muted ? 'soundOff' : 'soundOn', size: 18 })));
  }
  const uri = ad.video?.gif ? ad.video.url : closestSource(ad.imageSources, 1.91, 1)?.url || ad.imageUrl;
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
export function EasyAdView({ zone, variant = 'native', theme, style, refreshSeconds, active, language, country, city, media, sizes, placeholder = null, onAdLoaded, onNoFill, onPress, testID }) {
  const { ad, state, viewRef, open } = useEasyAd(zone, { refreshSeconds, active, language, country, city, sizes, media: media || (variant === 'banner' ? 'no_video' : 'any') });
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
  pad: { padding: 12 },
  label: { fontSize: 11, fontWeight: '600', marginBottom: 2 },
  title: { fontSize: 15, fontWeight: '700' },
  body: { fontSize: 13, marginTop: 2 },
  ctaRow: { flexDirection: 'row', marginTop: 10 },
  cta: { paddingHorizontal: 14, paddingVertical: 8 },
  ctaText: { fontSize: 13, fontWeight: '700' },
});
