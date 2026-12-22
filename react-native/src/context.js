import { createContext, useContext } from 'react';
import { Linking } from 'react-native';

export const Ctx = createContext(null);

export function useEasyAdContext() {
  const c = useContext(Ctx);
  if (!c) throw new Error('EasyAd : placez vos emplacements dans <EasyAdProvider publicKey="pk_live_…">.');
  return c;
}

export function useEasyAdClient() { return useEasyAdContext().client; }

export function deviceLanguage() {
  try { return Intl.DateTimeFormat().resolvedOptions().locale; } catch { return undefined; }
}

/** Ouvre la page de l'annonceur, et le retient : le retour dans l'application ne déclenche pas de publicité d'ouverture. */
export function openAd(client, ad) {
  if (!ad?.clickUrl) return;
  client.leftForAd = true;
  Linking.openURL(ad.clickUrl).catch(() => { client.leftForAd = false; });
}

/** Sans lecteur vidéo, on ne demande pas de vidéo : l'annonceur ne paie pas pour un clip que personne ne verrait. */
export function mediaFor(media, hasPlayer, client) {
  if (hasPlayer || media === 'image' || media === 'no_video') return media || 'any';
  if (media === 'video') client.onError?.(new Error('EasyAd : media="video" demande un lecteur vidéo (<EasyAdProvider video={…}>). Annonces sans vidéo en attendant.'));
  return 'no_video';
}
