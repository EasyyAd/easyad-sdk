import type { ReactNode, RefObject } from 'react';
import type { StyleProp, ViewStyle } from 'react-native';

export const VERSION: string;
export const DEFAULT_BASE_URL: string;

export interface EasyAdAd {
  id: string | null;
  token: string;
  /** Mention à afficher près de l'annonce (« Ad », « Annonce »…). */
  label: string;
  format: string;
  title: string;
  body: string;
  imageUrl: string | null;
  cta: string | null;
  clickUrl: string;
  expiresAt: number;
  isTest: boolean;
}

export interface Storage {
  getItem(key: string): Promise<string | null>;
  setItem(key: string, value: string): Promise<void>;
}

export interface ClientOptions {
  /** Clé publique de votre plateforme : pk_live_… (ou pk_test_… pour essayer). Jamais la clé secrète. */
  publicKey: string;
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
  exclude?: string[];
  subId?: string;
}

export class EasyAdClient {
  constructor(options: ClientOptions);
  readonly isTest: boolean;
  fetchAd(options: FetchOptions): Promise<EasyAdAd | null>;
  markViewed(ad: EasyAdAd | string): Promise<boolean>;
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
  children?: ReactNode;
}
export function EasyAdProvider(props: ProviderProps): JSX.Element;
export function useEasyAdClient(): EasyAdClient;

export interface UseEasyAdOptions { refreshSeconds?: number; language?: string; country?: string; exclude?: string[]; enabled?: boolean }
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
  theme?: Theme;
  style?: StyleProp<ViewStyle>;
  refreshSeconds?: number;
  language?: string;
  country?: string;
  placeholder?: ReactNode;
  onAdLoaded?: (ad: EasyAdAd) => void;
  onNoFill?: () => void;
  onPress?: (ad: EasyAdAd) => void;
  testID?: string;
}
export function EasyAdView(props: EasyAdViewProps): JSX.Element | null;
