// Types de @easyyad/bot-sdk

export interface EasyAdOptions {
  /** Clé secrète du bot (ea_live_…), dans votre espace EasyAd → Bots → Clé d'intégration. */
  apiKey: string;
  /** Pour un environnement de test. Défaut : https://api.easyyad.com/api/v1/sdk/bot */
  baseUrl?: string;
  /** Délai maximal d'un appel (défaut 4000 ms). */
  timeoutMs?: number;
  /** true pour recevoir les erreurs au lieu d'un simple `null`. */
  throwOnError?: boolean;
  /** Sel du hachage des identifiants utilisateurs (défaut : la clé). */
  userSalt?: string;
  logger?: (level: string, message: string, extra?: Record<string, unknown>) => void;
}

export interface EasyAdAd {
  placementId: string;
  text: string;
  parseMode: 'HTML';
  replyMarkup: { inline_keyboard: Array<Array<{ text: string; url: string; style?: string }>> };
  imageUrl: string | null;
  label: string;
  confirmWithinSeconds: number;
}

export interface NextAdParams {
  userId: string | number;
  locale?: string;
}

export declare class EasyAdError extends Error {
  status: number;
  code: string;
  retryAfterSeconds: number | null;
  constructor(message: string, extra?: { status?: number; code?: string; retryAfterSeconds?: number | null });
}

export interface EasyAdStats {
  periodDays: number;
  /** Votre part de ce que paie l'annonceur, en % (70 par défaut). */
  sharePercent: number;
  served: number;
  shown: number;
  unconfirmed: number;
  clicks: number;
  validClicks: number;
  earnedUsd: string;
  pendingSettlement: number;
  daily: Array<{ day: string; shown: number; views: number; clicks: number; earnedUsd: string }>;
}

export interface TelegramMessage {
  method: 'sendPhoto' | 'sendMessage';
  payload: Record<string, unknown>;
}

/** Message Telegram prêt à envoyer (méthode de l'API Bot et paramètres), pour toute bibliothèque. */
export declare function toTelegram(ad: EasyAdAd, chatId?: string | number): TelegramMessage;

export declare class EasyAd {
  constructor(options: EasyAdOptions);
  nextAd(params: NextAdParams): Promise<EasyAdAd | null>;
  markShown(placementId: string): Promise<boolean>;
  health(): Promise<Record<string, unknown> | null>;
  serve(params: NextAdParams & { send: (ad: EasyAdAd) => Promise<unknown> }): Promise<boolean>;
  /** Chiffres du bot sur 1 à 90 jours (30 par défaut). */
  stats(params?: { days?: number }): Promise<EasyAdStats | null>;
  toTelegram(ad: EasyAdAd, chatId?: string | number): TelegramMessage;
  /** true avec une clé de test (ea_test_…). */
  readonly isTest: boolean;
}

export default EasyAd;
