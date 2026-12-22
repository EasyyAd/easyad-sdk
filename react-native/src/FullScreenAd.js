// Publicités plein écran : à la demande (useFullScreenAd) et à l'ouverture de l'application (useAppOpenAd).
import React, { useCallback, useEffect, useRef, useState } from 'react';
import { AppState, Image, Modal, Platform, Pressable, SafeAreaView, StatusBar, StyleSheet, Text, View } from 'react-native';
import { deviceLanguage, mediaFor, openAd, useEasyAdContext } from './context.js';
import { AppOpenPolicy, closeDelay, MAX_AGE_MS } from './fullscreen-logic.js';
import { ViewTracker } from './visibility.js';

const h = React.createElement;
const FULL = { x: 0, y: 0, width: 1, height: 1 };

const TEXTS = {
  fr: { close: 'Fermer la publicité', wait: 'Fermeture possible dans {n} secondes', mute: 'Couper le son', unmute: 'Activer le son', sound: 'Son', noSound: 'Muet' },
  en: { close: 'Close the ad', wait: 'You can close in {n} seconds', mute: 'Mute', unmute: 'Unmute', sound: 'Sound', noSound: 'Muted' },
};

/** Posé une fois par EasyAdProvider : affiche l'annonce plein écran en cours. */
export function FullScreenHost() {
  const { controller } = useEasyAdContext();
  const [current, setCurrent] = useState(controller.current);
  useEffect(() => {
    controller.mounted += 1;
    const off = controller.subscribe(setCurrent);
    return () => {
      controller.mounted -= 1;
      off();
      if (!controller.mounted) controller.close();       // la promesse de show() se termine toujours
    };
  }, [controller]);
  return current ? h(FullScreenAd, { key: current.ad.token, ad: current.ad, options: current.options }) : null;
}

function FullScreenAd({ ad, options }) {
  const { client, controller, Video } = useEasyAdContext();
  const delay = closeDelay(options.closeAfter);
  const [left, setLeft] = useState(delay);
  const [muted, setMuted] = useState(true);
  const [active, setActive] = useState(AppState.currentState !== 'background');
  const activeRef = useRef(active);
  activeRef.current = active;
  const [videoFailed, setVideoFailed] = useState(false);
  const [ended, setEnded] = useState(false);
  const t = String(options.language || deviceLanguage() || 'fr').toLowerCase().startsWith('fr') ? TEXTS.fr : TEXTS.en;

  const gif = ad.video?.gif ? ad.video.url : null;
  const playVideo = Boolean(ad.video && !ad.video.gif && Video && !videoFailed);
  const picture = gif || ad.creative?.url || ad.imageUrl;
  // La vue ne compte qu'une fois le média affiché (ou en échec : le texte est alors l'annonce)
  const ready = useRef(!playVideo && !picture);
  const canClose = left <= 0 || ended;

  useEffect(() => {
    const sub = AppState.addEventListener('change', (s) => setActive(s === 'active'));
    return () => sub.remove();
  }, []);

  // Compte à rebours, arrêté quand l'application n'est plus au premier plan
  useEffect(() => {
    if (!active || left <= 0) return undefined;
    const id = setTimeout(() => setLeft((n) => n - 1), 1000);
    return () => clearTimeout(id);
  }, [left, active]);

  useEffect(() => {
    const tracker = new ViewTracker(() => { client.markViewed(ad); options.onViewed?.(ad); });
    const id = setInterval(() => { if (!tracker.done) tracker.sample(ready.current ? FULL : null, FULL, Date.now(), activeRef.current); }, 250);
    return () => clearInterval(id);
  }, [ad, client]);

  const loaded = () => { ready.current = true; };
  const press = () => { controller.clicked(); options.onPress?.(ad); openAd(client, ad); };
  const close = () => { if (canClose) controller.close(); };
  const accent = options.theme?.accent || '#2563EB';
  const accentText = options.theme?.accentText || '#FFFFFF';

  let media = null;
  if (playVideo) {
    media = h(Video, {
      uri: ad.video.url, start: ad.video.start, end: ad.video.end, muted, paused: !active, contain: true, style: StyleSheet.absoluteFill,
      onReady: loaded, onEnd: () => setEnded(true), onError: () => { ready.current = !picture; setVideoFailed(true); },
    });
  } else if (picture) {
    media = h(Image, { source: { uri: picture }, style: StyleSheet.absoluteFill, resizeMode: 'contain', onLoad: loaded, onError: loaded });
  }

  return h(Modal, { visible: true, animationType: 'fade', transparent: false, statusBarTranslucent: true, supportedOrientations: ['portrait', 'landscape'], onRequestClose: close },
    h(View, { style: s.root, testID: 'easyad-fullscreen' },
      h(SafeAreaView, { style: [s.flex, Platform.OS === 'android' ? { paddingTop: StatusBar.currentHeight || 0 } : null] },
        h(View, { style: s.top },
          h(Text, { style: s.label }, `${ad.label} · EasyAd${ad.isTest ? ' · test' : ''}`),
          h(View, { style: s.actions },
            playVideo ? h(Pressable, { onPress: () => setMuted((m) => !m), style: s.pill, hitSlop: 8, accessibilityRole: 'button', accessibilityLabel: muted ? t.unmute : t.mute, testID: 'easyad-sound' },
              h(Text, { style: s.pillText }, muted ? t.noSound : t.sound)) : null,
            h(Pressable, {
              onPress: close, disabled: !canClose, style: [s.pill, s.close, canClose ? s.closeReady : null], hitSlop: 12, accessibilityRole: 'button',
              accessibilityState: { disabled: !canClose }, accessibilityLabel: canClose ? t.close : t.wait.replace('{n}', String(left)), testID: 'easyad-close',
            }, h(Text, { style: [s.pillText, canClose ? s.closeText : null] }, canClose ? '✕' : String(left))))),
        media ? h(Pressable, { style: s.flex, onPress: press, accessibilityRole: 'link', accessibilityLabel: `${ad.label} : ${ad.title}`, testID: 'easyad-media' }, media) : h(View, { style: s.flex }),
        h(View, { style: s.bottom },
          h(Text, { style: s.title, numberOfLines: media ? 2 : 5 }, ad.title),
          ad.body ? h(Text, { style: s.body, numberOfLines: media ? 3 : 10 }, ad.body) : null,
          h(Pressable, { onPress: press, style: [s.cta, { backgroundColor: accent }], accessibilityRole: 'link', testID: 'easyad-cta' },
            h(Text, { style: [s.ctaText, { color: accentText }], numberOfLines: 1 }, ad.cta || 'EasyAd'))),
        media ? null : h(View, { style: s.flex }))));
}

/** Annonce plein écran gardée prête, avec son âge. Commun aux deux usages. */
function useLoadedAd(zone, { media = 'any', language, country }) {
  const { client, Video } = useEasyAdContext();
  const ref = useRef(null);
  const busy = useRef(null);
  const alive = useRef(true);
  const [state, setState] = useState('idle');               // idle | loading | ready | empty
  useEffect(() => { alive.current = true; return () => { alive.current = false; }; }, []);

  const take = useCallback(() => {
    const x = ref.current;
    ref.current = null;
    return x && Date.now() - x.at < MAX_AGE_MS && Date.now() < x.ad.expiresAt ? x.ad : null;
  }, []);
  const load = useCallback(() => {
    const x = ref.current;
    if (x && Date.now() - x.at < MAX_AGE_MS && Date.now() < x.ad.expiresAt) return Promise.resolve(true);
    if (busy.current) return busy.current;
    if (alive.current) setState('loading');
    busy.current = client.fetchAd({ zone, media: mediaFor(media, Boolean(Video), client), language: language || deviceLanguage(), country }).then((ad) => {
      busy.current = null;
      ref.current = ad ? { ad, at: Date.now() } : null;
      if (ad?.imageUrl) Image.prefetch?.(ad.imageUrl)?.catch?.(() => {});
      if (alive.current) setState(ad ? 'ready' : 'empty');
      return Boolean(ad);
    });
    return busy.current;
  }, [client, zone, media, language, country, Video]);

  return { state, setState, load, take };
}

/**
 * Publicité plein écran affichée quand vous l'appelez (fin d'un niveau, passage d'un écran à un autre…).
 *   const ad = useFullScreenAd('interstitial');
 *   await ad.show();           // se termine à la fermeture ; rien ne s'affiche si aucune annonce n'est prête
 */
export function useFullScreenAd(zone, options = {}) {
  const { controller } = useEasyAdContext();
  const { preload = true, minIntervalSeconds = 30, closeAfter, theme, onViewed, onPress, language } = options;
  const { state, setState, load, take } = useLoadedAd(zone, options);
  const opts = useRef({});
  opts.current = { closeAfter, minIntervalSeconds, theme, onViewed, onPress, language };

  useEffect(() => { if (preload) load(); }, [preload, load]);

  const show = useCallback(async () => {
    const reason = controller.refusal(opts.current.minIntervalSeconds);
    if (reason) return { shown: false, clicked: false, reason };
    const ad = take();
    if (!ad) {
      load();                                               // prête pour la prochaine fois
      return { shown: false, clicked: false, reason: 'not_ready' };
    }
    setState('idle');
    const res = await controller.present(ad, opts.current);
    if (preload) load();
    return res;
  }, [controller, take, load, preload]);

  return { ready: state === 'ready', loading: state === 'loading', load, show };
}

/**
 * Publicité à l'ouverture de l'application : au lancement et au retour au premier plan, avec des garde-fous
 * (pas aux premiers lancements, un intervalle minimum, jamais au retour d'une annonce). Si l'annonce n'arrive pas
 * à temps, l'application s'ouvre normalement : rien n'apparaît en retard.
 */
export function useAppOpenAd(zone, options = {}) {
  const { client, controller } = useEasyAdContext();
  const {
    enabled = true, onLaunch = true, onResume = true, minIntervalMinutes = 240, minBackgroundSeconds = 30, skipFirstLaunches = 1,
    timeoutMs = 3000, closeAfter, theme, onViewed, onPress, language, canShow,
  } = options;
  const { load, take } = useLoadedAd(zone, options);
  const opts = useRef({});
  opts.current = { closeAfter, theme, onViewed, onPress, language, canShow };
  const policy = useRef(null);
  if (!policy.current) policy.current = new AppOpenPolicy({ storage: client.storage, minIntervalMinutes, minBackgroundSeconds, skipFirstLaunches });

  useEffect(() => {
    if (!enabled) return undefined;
    let stopped = false;
    const p = policy.current;
    const tryShow = async () => {
      const started = Date.now();
      const ok = await Promise.race([load(), new Promise((r) => { setTimeout(() => r(false), timeoutMs); })]);
      // Trop tard, application quittée entre-temps, autre publicité à l'écran ou refus de l'application : on s'abstient
      if (!ok || stopped || Date.now() - started > timeoutMs || AppState.currentState !== 'active') return;
      if (opts.current.canShow && !opts.current.canShow()) return;
      if (controller.refusal(30)) return;
      const ad = take();
      if (!ad) return;
      p.shown();
      await controller.present(ad, opts.current);
    };
    p.launch().then(() => { if (!stopped && onLaunch && p.coldStart()) tryShow(); });
    const sub = AppState.addEventListener('change', (state) => {
      if (state === 'background') p.background();
      else if (state === 'active') {
        const fromAd = client.leftForAd;
        client.leftForAd = false;
        if (p.resume({ fromAd }) && onResume) tryShow();
      }
    });
    return () => { stopped = true; sub.remove(); };
  }, [enabled, onLaunch, onResume, timeoutMs, client, controller, load, take]);
}

/** Version composant de useAppOpenAd : à poser une fois, dans EasyAdProvider. N'affiche rien par lui-même. */
export function AppOpenAd({ zone, ...options }) {
  useAppOpenAd(zone, options);
  return null;
}

const s = StyleSheet.create({
  root: { flex: 1, backgroundColor: '#0B1220' },
  flex: { flex: 1 },
  top: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', paddingHorizontal: 14, paddingVertical: 8, minHeight: 56 },
  actions: { flexDirection: 'row', alignItems: 'center', gap: 8 },
  label: { color: '#C7D2EA', fontSize: 12, fontWeight: '600' },
  pill: { minWidth: 40, height: 40, borderRadius: 20, paddingHorizontal: 12, alignItems: 'center', justifyContent: 'center', backgroundColor: 'rgba(255,255,255,0.16)' },
  pillText: { color: '#FFFFFF', fontSize: 14, fontWeight: '700' },
  close: { width: 44, height: 44, borderRadius: 22, paddingHorizontal: 0 },
  closeReady: { backgroundColor: '#FFFFFF' },
  closeText: { color: '#0B1220', fontSize: 18 },
  bottom: { padding: 18, gap: 6 },
  title: { color: '#FFFFFF', fontSize: 20, fontWeight: '800' },
  body: { color: '#C7D2EA', fontSize: 15, lineHeight: 21 },
  cta: { marginTop: 10, minHeight: 50, borderRadius: 14, alignItems: 'center', justifyContent: 'center', paddingHorizontal: 18 },
  ctaText: { fontSize: 16, fontWeight: '800' },
});
