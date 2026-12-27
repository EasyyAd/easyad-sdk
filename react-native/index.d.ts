import type { ComponentType, ReactNode, RefObject } from 'react';
import type { StyleProp, ViewStyle } from 'react-native';

export const VERSION: string;
export const DEFAULT_BASE_URL: string;

/** « any » (au choix), « image », « video » ou « no_video ». */
export type Media = 'any' | 'image' | 'video' | 'no_video';
export const MEDIA: Media[];

export interface MediaSource { url: string; ratio: string; width: number; height: number }

export interface EasyAdAd {
  id: string | null;
  token: string;
  /** Mention à afficher près de l'annonce (« Ad », « Annonce »…). */
  label: string;
  format: string;
  title: string;
  body: string;
  imageUrl: string | null;
  /** Vidéo ou GIF ; start et end (secondes) : l'extrait choisi par l'annonceur. */
  video: { url: string; gif: boolean; start: number | null; end: number | null;
    /** true : vidéo entière en plein écran, prévue avec le son. */
    sound: boolean;
    /** La même vidéo à d'autres formes (9:16, 16:9, 1:1). */
    sources: MediaSource[] } | null;
  /** La même image à d'autres formes (9:16, 16:9, 1:1, 4:5) ; vide si l'annonceur n'en a pas. */
  imageSources: MediaSource[];
  /** Visuel de l'annonceur à une taille exacte (option sizes), à montrer tel quel. */
  creative: { url: string; width: number; height: number } | null;
  /** Application promue, d'après sa fiche Google Play ou App Store. */
  app: { store: 'google_play' | 'app_store'; name: string; iconUrl: string | null; developer: string | null; rating: number | null } | null;
  /** Réglages plein écran de la zone (null : pas de réglage). */
  adsInRow: number | null;
  closeAfter: number | null;
  cta: string | null;
  clickUrl: string;
  expiresAt: number;
  /** Secondes à l'écran avant l'annonce suivante (null : pas de rotation). */
  refreshSeconds: number | null;
  isTest: boolean;
}

export interface Storage {
  getItem(key: string): Promise<string | null>;
  setItem(key: string, value: string): Promise<void>;
}

export interface ClientOptions {
  /** Identifiant de votre application (ea-app-…), créé dans publisher.easyyad.com. */
  appId?: string;
  /** Nom de package Android ou bundle id iOS : doit être celui de l'application inscrite. */
  packageName?: string;
  /** Annonces factices, rien n'est compté (avec appId). */
  testMode?: boolean;
  /** Compte revendeur : clé publique de votre plateforme, pk_live_… (ou pk_test_…). Jamais la clé secrète. */
  publicKey?: string;
  /** Votre identifiant pour cette application ou cet utilisateur. « app » par défaut. */
  subId?: string;
  baseUrl?: string;
  timeoutMs?: number;
  /** AsyncStorage (ou équivalent) : garde l'identifiant anonyme d'installation. */
  storage?: Storage;
  platform?: string;
  fetch?: typeof fetch;
  onError?: (error: Error) => void;
  throwErrors?: boolean;
}

export interface FetchOptions {
  zone: string;
  language?: string;
  country?: string;
  /** Ville de la personne, si votre application la connaît (« Bouaké ») : les annonces de sa ville passent en priorité. */
  city?: string;
  exclude?: string[];
  media?: Media;
  /** Tailles de bannière acceptées, par préférence : ['320x50', '300x250']. */
  sizes?: string[];
  subId?: string;
  /** Annonce suivante d'un emplacement resté à l'écran : si la réponse est null, gardez l'annonce en place. */
  rotation?: boolean;
}

export class EasyAdClient {
  constructor(options: ClientOptions);
  readonly isTest: boolean;
  fetchAd(options: FetchOptions): Promise<EasyAdAd | null>;
  /** shown: 'image' quand la vidéo n'a pas pu être lue et que l'image l'a remplacée. */
  markViewed(ad: EasyAdAd | string, options?: { shown?: 'image' | 'video' }): Promise<boolean>;
  /** La vidéo n'a pas pu être lue : la vue sera comptée au prix de l'image. Le SDK le fait seul. */
  videoFailed(ad: EasyAdAd): void;
  visitorId(): Promise<string>;
  health(): Promise<boolean>;
}

export function normalizeLanguage(locale?: string): string | undefined;
export function visibleRatio(rect: { x: number; y: number; width: number; height: number }, screen: { width: number; height: number }): number;
export class ViewTracker {
  constructor(onViewed: () => void, options?: { minRatio?: number; minMs?: number });
  readonly done: boolean;
  sample(rect: { x: number; y: number; width: number; height: number }, screen: { width: number; height: number }, now?: number, active?: boolean): boolean;
  reset(): void;
}

export interface ProviderProps extends Partial<ClientOptions> {
  client?: EasyAdClient;
  /** Lecteur vidéo : reactNativeVideo(Video) ou expoVideo({ VideoView, useVideoPlayer }). Sans lui, aucune vidéo n'est demandée. */
  video?: VideoPlayer;
  /** Publicité à l'ouverture de l'application. */
  appOpen?: AppOpenOptions & { zone: string };
  children?: ReactNode;
}
export function EasyAdProvider(props: ProviderProps): JSX.Element;
export function useEasyAdClient(): EasyAdClient;

export interface UseEasyAdOptions { refreshSeconds?: number | false; active?: boolean; language?: string; country?: string; city?: string; exclude?: string[]; enabled?: boolean; media?: Media; sizes?: string[] }
export function useEasyAd(zone: string, options?: UseEasyAdOptions): {
  ad: EasyAdAd | null;
  state: 'loading' | 'ready' | 'empty';
  /** À poser sur le conteneur de votre annonce : sert à compter la vue. */
  viewRef: RefObject<any>;
  /** Ouvre la page de l'annonceur. */
  open(): void;
  reload(): Promise<void>;
};

export interface Theme { background?: string; text?: string; muted?: string; accent?: string; accentText?: string; border?: string; radius?: number }
export interface EasyAdViewProps {
  zone: string;
  variant?: 'native' | 'banner';
  /** Par défaut : « any » en natif, « no_video » en bandeau. */
  media?: Media;
  sizes?: string[];
  theme?: Theme;
  style?: StyleProp<ViewStyle>;
  /** Par défaut : le délai choisi par EasyAd (40 à 60 s). Un nombre plus grand l'allonge, 0 coupe la rotation. */
  refreshSeconds?: number | false;
  /** false : l'écran est recouvert par un autre (useIsFocused() de React Navigation), rien n'est compté ni changé. */
  active?: boolean;
  language?: string;
  country?: string;
  /** Ville de la personne, si votre application la connaît (« Bouaké ») : les annonces de sa ville passent en priorité. */
  city?: string;
  placeholder?: ReactNode;
  onAdLoaded?: (ad: EasyAdAd) => void;
  onNoFill?: () => void;
  onPress?: (ad: EasyAdAd) => void;
  testID?: string;
}
export function EasyAdView(props: EasyAdViewProps): JSX.Element | null;

export interface VideoPlayerProps {
  uri: string; start: number | null; end: number | null; muted: boolean; paused: boolean; contain: boolean;
  style?: StyleProp<ViewStyle>; onReady?(): void; onEnd?(): void; onError?(): void;
}
export type VideoPlayer = ComponentType<VideoPlayerProps>;
export function reactNativeVideo(Video: any): VideoPlayer;
export function expoVideo(modules: { VideoView: any; useVideoPlayer: any }): VideoPlayer;

export interface FullScreenOptions {
  media?: Media;
  /** Annonces à la suite, 1 ou 2. Par défaut : le réglage de la zone. */
  adsInRow?: 1 | 2;
  /** Secondes avant de pouvoir fermer (15 au plus). Par défaut : le réglage de la zone, sinon 5. Une vidéo terminée peut toujours être fermée. */
  closeAfter?: number;
  theme?: Pick<Theme, 'accent' | 'accentText'>;
  language?: string;
  country?: string;
  /** Ville de la personne, si votre application la connaît (« Bouaké ») : les annonces de sa ville passent en priorité. */
  city?: string;
  onViewed?: (ad: EasyAdAd) => void;
  onPress?: (ad: EasyAdAd) => void;
}
export interface UseFullScreenAdOptions extends FullScreenOptions {
  /** Charge l'annonce d'avance (oui par défaut). */
  preload?: boolean;
  /** Secondes minimum entre deux publicités plein écran (30 par défaut). */
  minIntervalSeconds?: number;
}
export interface FullScreenResult {
  shown: boolean;
  clicked: boolean;
  reason: null | 'not_ready' | 'busy' | 'too_soon' | 'no_provider';
}
export function useFullScreenAd(zone: string, options?: UseFullScreenAdOptions): {
  ready: boolean;
  loading: boolean;
  load(): Promise<boolean>;
  /** Affiche l'annonce prête ; se termine à la fermeture. Ne lève jamais d'erreur. */
  show(): Promise<FullScreenResult>;
};

export interface AppOpenOptions extends FullScreenOptions {
  enabled?: boolean;
  /** Au lancement (oui par défaut). */
  onLaunch?: boolean;
  /** Au retour au premier plan (oui par défaut). */
  onResume?: boolean;
  /** Minutes entre deux publicités d'ouverture (240 par défaut). */
  minIntervalMinutes?: number;
  /** Absence minimum avant une publicité au retour (30 secondes par défaut). */
  minBackgroundSeconds?: number;
  /** Premiers lancements sans publicité (1 par défaut ; demande storage). */
  skipFirstLaunches?: number;
  /** Au-delà de ce délai, l'application s'ouvre sans publicité (3000 par défaut). */
  timeoutMs?: number;
  /** Votre dernier mot, juste avant l'affichage (paiement en cours, abonné…). */
  canShow?: () => boolean;
}
export function useAppOpenAd(zone: string, options?: AppOpenOptions): void;
export function AppOpenAd(props: AppOpenOptions & { zone: string }): null;
