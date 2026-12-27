// Publicités plein écran : à la demande (useFullScreenAd) et à l'ouverture de l'application (useAppOpenAd).
import React, { useCallback, useEffect, useRef, useState } from 'react';
import { AccessibilityInfo, Animated, AppState, Image, Modal, Platform, Pressable, SafeAreaView, ScrollView, StatusBar, StyleSheet, Text, useWindowDimensions, View } from 'react-native';
import { deviceLanguage, mediaFor, openAd, useEasyAdContext } from './context.js';
import { adsInRow, AppOpenPolicy, closeDelay, closestSource, MAX_AGE_MS, waitSecond } from './fullscreen-logic.js';
import { Icon } from './icons.js';
import { ViewTracker } from './visibility.js';

const h = React.createElement;
const FULL = { x: 0, y: 0, width: 1, height: 1 };

const TEXTS = {
  fr: { closeWord: 'Fermer', nextWord: 'Suivante', close: 'Fermer la publicité', wait: 'Fermeture possible dans {n} secondes', mute: 'Couper le son', unmute: 'Activer le son', next: 'Annonce suivante', count: 'Annonce {n} sur {m}' },
  en: { closeWord: 'Close', nextWord: 'Next', close: 'Close the ad', wait: 'You can close in {n} seconds', mute: 'Mute', unmute: 'Unmute', next: 'Next ad', count: 'Ad {n} of {m}' },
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
  return current ? h(Sequence, { key: current.ad.token, ads: [current.ad, current.next].filter(Boolean), options: current.options }) : null;
}

/** Une ou deux annonces à la suite, dans la même fenêtre. */
function Sequence({ ads, options }) {
  const { controller } = useEasyAdContext();
  const [index, setIndex] = useState(0);
  const back = useRef(null);
  const last = index >= ads.length - 1;
  const done = () => { if (last) controller.close(); else setIndex(index + 1); };
  return h(Modal, { visible: true, animationType: 'fade', transparent: false, statusBarTranslucent: true, supportedOrientations: ['portrait', 'landscape'], onRequestClose: () => back.current?.() },
    h(FullScreenAd, { key: ads[index].token, ad: ads[index], options, position: index + 1, total: ads.length, onDone: done, back }));
}

function FullScreenAd({ ad, options, position, total, onDone, back }) {
  const { client, controller, Video } = useEasyAdContext();
  const delay = closeDelay(options.closeAfter ?? ad.closeAfter);
  const { width, height } = useWindowDimensions();
  const [ratio, setRatio] = useState(1.91);
  const [left, setLeft] = useState(delay);
  // Vidéo entière prévue avec le son : il est actif au départ (le mode silencieux du téléphone reste respecté)
  const [muted, setMuted] = useState(!ad.video?.sound);
  const [active, setActive] = useState(AppState.currentState !== 'background');
  const activeRef = useRef(active);
  activeRef.current = active;
  const [videoFailed, setVideoFailed] = useState(false);
  const [ended, setEnded] = useState(false);
  const t = String(options.language || deviceLanguage() || 'fr').toLowerCase().startsWith('fr') ? TEXTS.fr : TEXTS.en;

  const gif = ad.video?.gif ? ad.video.url : null;
  const playVideo = Boolean(ad.video && !ad.video.gif && Video && !videoFailed);
  // Forme la plus proche de l'écran, gardée si le téléphone tourne pendant la lecture
  const [shape] = useState(() => ({ video: closestSource(ad.video?.sources, width, height), image: closestSource(ad.imageSources, width, height) }));
  const picture = gif || shape.image?.url || ad.creative?.url || ad.imageUrl;
  // La vue ne compte qu'une fois le média affiché (ou en échec : le texte est alors l'annonce)
  const ready = useRef(!playVideo && !picture);
  const canClose = left <= 0 || ended;
  const last = position === total;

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
  // Forme de l'image, pour la montrer en entier à toute la largeur
  useEffect(() => { if (picture) Image.getSize?.(picture, (w, hh) => { if (w > 0 && hh > 0) setRatio(w / hh); }, () => {}); }, [picture]);
  const press = () => { controller.clicked(); options.onPress?.(ad); openAd(client, ad); };
  const close = () => { if (canClose) onDone(); };
  back.current = close;
  const accent = options.theme?.accent || '#2563EB';
  const accentText = options.theme?.accentText || '#FFFFFF';

  const landscape = width > height * 1.1;
  const fr = t === TEXTS.fr;
  const app = ad.app;
  const icon = app?.iconUrl ? h(Image, { source: { uri: app.iconUrl }, style: s.icon, accessible: false, testID: 'easyad-icon' }) : null;

  let media = null;
  if (playVideo) {
    media = h(Video, {
      uri: shape.video?.url || ad.video.url, start: ad.video.start, end: ad.video.end, muted, paused: !active, contain: true, style: StyleSheet.absoluteFill,
      onReady: loaded, onEnd: () => setEnded(true), onError: () => { client.videoFailed(ad); ready.current = !picture; setVideoFailed(true); },
    });
  } else if (picture) {
    media = h(Image, { source: { uri: picture }, style: StyleSheet.absoluteFill, resizeMode: 'contain', onLoad: loaded, onError: loaded });
  }
  // Vidéo ou image en hauteur : elle prend tout l'écran, les textes et le bouton par-dessus, en bas
  const tall = !landscape && Boolean(media) && (playVideo ? shape.video : !gif && shape.image)?.ratio === '9:16';
  const overlap = Boolean(icon && media && !landscape && !tall);

  const texts = h(View, { style: overlap ? s.textsOverlap : s.texts },
    icon,
    h(Text, { style: s.title, numberOfLines: media ? 2 : 5 }, ad.title),
    app ? h(Text, { style: s.app, numberOfLines: 1 }, [
      app.name !== ad.title ? app.name : null,
      app.rating ? `★ ${app.rating.toFixed(1).replace('.', fr ? ',' : '.')}` : null,
      app.store === 'app_store' ? 'App Store' : 'Google Play',
    ].filter(Boolean).join(' · ')) : null,
    ad.body ? h(Text, { style: s.body, numberOfLines: media ? 3 : 10 }, ad.body) : null);

  const bottom = h(View, { style: s.bottom },
    h(Pressable, { onPress: press, style: [s.cta, { backgroundColor: accent }], accessibilityRole: 'link', testID: 'easyad-cta' },
      h(Text, { style: [s.ctaText, { color: accentText }], numberOfLines: 1 }, ad.cta || 'EasyAd')),
    h(View, { style: s.track, accessible: false }, h(View, { style: [s.bar, { width: `${canClose || !delay ? 100 : Math.round((1 - left / delay) * 100)}%` }] })),
    h(View, { style: s.foot },
      h(Text, { style: s.label }, `${ad.label} · EasyAd${ad.isTest ? ' · test' : ''}`),
      total > 1 ? h(Text, { style: s.label }, t.count.replace('{n}', String(position)).replace('{m}', String(total))) : null));

  // Image : à toute la largeur, avec sa propre forme ; vidéo : toute la place libre
  const mediaStyle = landscape || playVideo || tall ? s.flex : { width: '100%', aspectRatio: ratio, flexShrink: 1 };
  const touch = media ? h(Pressable, { style: mediaStyle, onPress: press, accessibilityRole: 'link', accessibilityLabel: `${ad.label} : ${ad.title}`, testID: 'easyad-media' }, media) : null;
  const cover = tall ? h(View, { style: s.flex, pointerEvents: 'box-none' },
    h(View, { style: s.flex, pointerEvents: 'none' }),
    h(View, { style: s.panel },
      h(View, { style: s.line },
        app?.iconUrl ? h(Image, { source: { uri: app.iconUrl }, style: s.smallIcon, accessible: false, testID: 'easyad-icon' }) : null,
        h(View, { style: s.flex },
          h(Text, { style: [s.title, s.left], numberOfLines: 2 }, ad.title),
          ad.body ? h(Text, { style: [s.body, s.left], numberOfLines: 2 }, ad.body) : null)),
      bottom)) : null;
  const scroll = h(ScrollView, { style: s.flex, contentContainerStyle: s.center }, texts, bottom);
  const inset = Platform.OS === 'android' ? StatusBar.currentHeight || 0 : 0;
  const backdrop = ad.imageUrl || picture;

  return h(View, { style: s.root, testID: 'easyad-fullscreen' },
    // Fond : l'image de l'annonce, floutée et assombrie, pour que le texte reste lisible
    backdrop ? h(Image, { source: { uri: backdrop }, style: StyleSheet.absoluteFill, resizeMode: 'cover', blurRadius: 40, accessible: false }) : null,
    h(View, { style: [StyleSheet.absoluteFill, s.shade] }),
    tall ? h(View, { style: StyleSheet.absoluteFill }, touch) : null,
    h(SafeAreaView, { style: s.flex, pointerEvents: 'box-none' },
      tall ? cover : !media ? scroll
        : landscape ? h(View, { style: s.row }, touch, scroll)
          : h(View, { style: s.flex }, h(View, { style: s.flex }, touch, texts), bottom)),
    h(SafeAreaView, { style: s.over, pointerEvents: 'box-none' },
      h(View, { style: [s.actions, { marginTop: inset + 12 }], pointerEvents: 'box-none' },
        playVideo ? h(Pressable, { onPress: () => setMuted((m) => !m), style: s.pill, hitSlop: 8, accessibilityRole: 'button', accessibilityLabel: muted ? t.unmute : t.mute, testID: 'easyad-sound' },
          h(Icon, { name: muted ? 'soundOff' : 'soundOn' })) : null,
        h(Pressable, {
          onPress: close, disabled: !canClose, style: s.pill, hitSlop: 12, accessibilityRole: 'button',
          accessibilityState: { disabled: !canClose }, accessibilityLabel: !canClose ? t.wait.replace('{n}', String(left)) : last ? t.close : t.next, testID: 'easyad-close',
        }, canClose ? h(CloseMark, { word: last ? t.closeWord : t.nextWord, icon: last ? 'close' : 'next' }) : h(Text, { style: s.pillText }, String(left))))));
}

/** « Fermer » et sa croix ; après deux secondes, le texte se replie et seule la croix reste. */
function CloseMark({ word, icon }) {
  const [open] = useState(() => new Animated.Value(1));
  const [width, setWidth] = useState(0);
  useEffect(() => {
    let run = null;
    let still = false;
    AccessibilityInfo.isReduceMotionEnabled?.()?.then?.((v) => { still = v; })?.catch?.(() => {});
    const id = setTimeout(() => {
      if (still) { open.setValue(0); return; }
      run = Animated.timing(open, { toValue: 0, duration: 450, useNativeDriver: false });
      run.start();
    }, 2200);
    return () => { clearTimeout(id); run?.stop(); };
  }, [open]);
  // Largeur mesurée une fois, pour se replier sans à-coup ; avant la mesure, le texte garde sa place naturelle
  const fold = width ? { width: open.interpolate({ inputRange: [0, 1], outputRange: [0, width] }) } : null;
  return h(View, { style: s.mark },
    h(Animated.View, { style: [s.word, { opacity: open }, fold], onLayout: (e) => { const w = e.nativeEvent.layout.width; if (!width && w > 0) setWidth(Math.ceil(w)); } },
      h(Text, { style: [s.pillText, s.wordText, width ? { width } : null], numberOfLines: 1, testID: 'easyad-close-word' }, word)),
    h(Icon, { name: icon, size: 20 }));
}

/** Annonce plein écran gardée prête, avec son âge. Commun aux deux usages. */
function useLoadedAd(zone, { media = 'any', language, country, city, adsInRow: row }) {
  const { client, Video } = useEasyAdContext();
  const ref = useRef(null);
  const busy = useRef(null);
  const alive = useRef(true);
  const [state, setState] = useState('idle');               // idle | loading | ready | empty
  useEffect(() => { alive.current = true; return () => { alive.current = false; }; }, []);

  const take = useCallback(() => {
    const x = ref.current;
    ref.current = null;
    return x && Date.now() - x.at < MAX_AGE_MS && Date.now() < x.ad.expiresAt ? x : null;
  }, []);
  const load = useCallback(() => {
    const x = ref.current;
    if (x && Date.now() - x.at < MAX_AGE_MS && Date.now() < x.ad.expiresAt) return Promise.resolve(true);
    if (busy.current) return busy.current;
    if (alive.current) setState('loading');
    const fetchOne = (exclude) => client.fetchAd({ zone, media: mediaFor(media, Boolean(Video), client), language: language || deviceLanguage(), country, city, exclude });
    busy.current = fetchOne().then((ad) => {
      busy.current = null;
      const x = ad ? { ad, next: null, more: null, at: Date.now() } : null;
      ref.current = x;
      if (x && adsInRow(row, ad) > 1) {
        // Une autre annonce, pour le même affichage ; sinon la première reste seule
        x.more = fetchOne([ad.id]).then((b) => { if (b && (b.id == null || b.id !== ad.id)) x.next = b; });
      }
      if (ad?.imageUrl) Image.prefetch?.(ad.imageUrl)?.catch?.(() => {});
      if (alive.current) setState(ad ? 'ready' : 'empty');
      return Boolean(ad);
    });
    return busy.current;
  }, [client, zone, media, language, country, city, row, Video]);

  const more = useCallback(() => ref.current?.more, []);

  return { state, setState, load, take, more };
}

/**
 * Publicité plein écran affichée quand vous l'appelez (fin d'un niveau, passage d'un écran à un autre…).
 *   const ad = useFullScreenAd('interstitial');
 *   await ad.show();           // se termine à la fermeture ; rien ne s'affiche si aucune annonce n'est prête
 */
export function useFullScreenAd(zone, options = {}) {
  const { controller } = useEasyAdContext();
  const { preload = true, minIntervalSeconds = 30, closeAfter, theme, onViewed, onPress, language } = options;
  const { state, setState, load, take, more } = useLoadedAd(zone, options);
  const starting = useRef(false);
  const opts = useRef({});
  opts.current = { closeAfter, minIntervalSeconds, theme, onViewed, onPress, language };

  useEffect(() => { if (preload) load(); }, [preload, load]);

  const show = useCallback(async () => {
    const reason = controller.refusal(opts.current.minIntervalSeconds);
    if (reason) return { shown: false, clicked: false, reason };
    // Zone réglée sur deux annonces : la deuxième peut être encore en route quand show() suit de près le chargement
    if (starting.current) return { shown: false, clicked: false, reason: 'busy' };
    starting.current = true;
    try { await waitSecond(more()); } finally { starting.current = false; }
    const got = take();
    if (!got) {
      load();                                               // prête pour la prochaine fois
      return { shown: false, clicked: false, reason: 'not_ready' };
    }
    setState('idle');
    const res = await controller.present(got.ad, opts.current, got.next);
    if (preload) load();
    return res;
  }, [controller, take, load, more, preload]);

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
  const { load, take, more } = useLoadedAd(zone, options);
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
      // Deuxième annonce de la zone : attendue une seconde au plus
      if (ok) await waitSecond(more(), 1000);
      // Trop tard, application quittée entre-temps, autre publicité à l'écran ou refus de l'application : on s'abstient
      if (!ok || stopped || Date.now() - started > timeoutMs + 1000 || AppState.currentState !== 'active') return;
      if (opts.current.canShow && !opts.current.canShow()) return;
      if (controller.refusal(30)) return;
      const got = take();
      if (!got) return;
      p.shown();
      await controller.present(got.ad, opts.current, got.next);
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
  }, [enabled, onLaunch, onResume, timeoutMs, client, controller, load, take, more]);
}

/** Version composant de useAppOpenAd : à poser une fois, dans EasyAdProvider. N'affiche rien par lui-même. */
export function AppOpenAd({ zone, ...options }) {
  useAppOpenAd(zone, options);
  return null;
}

const s = StyleSheet.create({
  root: { flex: 1, backgroundColor: '#0B1220' },
  shade: { backgroundColor: 'rgba(11,18,32,0.68)' },
  flex: { flex: 1 },
  row: { flex: 1, flexDirection: 'row' },
  over: { position: 'absolute', top: 0, left: 0, right: 0 },
  center: { flexGrow: 1, justifyContent: 'center', paddingTop: 56 },
  actions: { flexDirection: 'row', alignItems: 'center', justifyContent: 'flex-end', gap: 8, marginRight: 12 },
  label: { color: '#D5DDF0', fontSize: 12, fontWeight: '600' },
  pill: { minWidth: 44, height: 44, borderRadius: 22, paddingHorizontal: 12, alignItems: 'center', justifyContent: 'center', backgroundColor: 'rgba(11,18,32,0.7)' },
  pillText: { color: '#FFFFFF', fontSize: 14, fontWeight: '700' },
  mark: { flexDirection: 'row', alignItems: 'center' },
  word: { overflow: 'hidden' },
  wordText: { paddingRight: 7 },
  texts: { paddingHorizontal: 24, paddingVertical: 18, gap: 8, alignItems: 'center' },
  textsOverlap: { paddingHorizontal: 24, paddingBottom: 18, gap: 8, alignItems: 'center', marginTop: -34 },
  icon: { width: 96, height: 96, borderRadius: 22, marginBottom: 6 },
  panel: { backgroundColor: 'rgba(11,18,32,0.72)', paddingTop: 14, gap: 12 },
  line: { flexDirection: 'row', gap: 12, paddingHorizontal: 24, alignItems: 'center' },
  smallIcon: { width: 56, height: 56, borderRadius: 13 },
  left: { textAlign: 'left', fontSize: 15, lineHeight: 20 },
  title: { color: '#FFFFFF', fontSize: 24, lineHeight: 30, fontWeight: '800', textAlign: 'center' },
  app: { color: '#FFFFFF', fontSize: 14, fontWeight: '600' },
  body: { color: '#D5DDF0', fontSize: 15, lineHeight: 21, textAlign: 'center' },
  bottom: { paddingHorizontal: 24, paddingBottom: 14 },
  cta: { minHeight: 52, borderRadius: 14, alignItems: 'center', justifyContent: 'center', paddingHorizontal: 18 },
  ctaText: { fontSize: 16, fontWeight: '800' },
  track: { height: 3, borderRadius: 2, marginTop: 16, backgroundColor: 'rgba(255,255,255,0.25)', overflow: 'hidden' },
  bar: { height: 3, backgroundColor: '#FFFFFF' },
  foot: { flexDirection: 'row', justifyContent: 'space-between', marginTop: 10 },
});
