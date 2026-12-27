# @easyyad/react-native — publicités EasyAd pour React Native

Affichez des publicités [EasyAd](https://easyyad.com) dans votre application React Native ou Expo et touchez votre
part de ce que paient les annonceurs. Les annonces sont **natives** : elles prennent vos couleurs, ou votre propre
design. Une panne de notre côté ne casse jamais votre application.

> **English** — Show EasyAd ads in your React Native or Expo app and earn your share of what advertisers pay.
> Native ads that follow your colours or your own design; an outage on our side never breaks your app.
> Native, banner, video, full-screen (interstitial) and app-open formats.
> Add your app and create zones on [publisher.easyyad.com](https://publisher.easyyad.com), then use `<EasyAdProvider>` and `<EasyAdView>`.

## Avant de commencer

1. Sur [publisher.easyyad.com](https://publisher.easyyad.com), ouvrez **Applications** et ajoutez la vôtre avec
   l'adresse de sa fiche Google Play ou App Store (ou son nom de package si elle n'est pas encore publiée).
2. Créez vos **zones** (native, bannière, plein écran, ouverture) et copiez l'**identifiant de l'application**
   (`ea-app-…`). Des annonces de test s'affichent aussitôt.
3. Prouvez que l'application est à vous : une ligne dans le fichier `app-ads.txt` du site indiqué sur la fiche du store.

L'identifiant ne marche que dans l'application inscrite : le SDK envoie son nom de package avec chaque demande.

**Compte revendeur** ([partners.easyyad.com](https://partners.easyyad.com)) : donnez la clé publique de votre
plateforme (`pk_live_…`, ou `pk_test_…` pour essayer) avec `publicKey` à la place de `appId`. Jamais la clé secrète
(`sk_…`) dans une application.

## Installation

```bash
npm install @easyyad/react-native
# conseillé, pour garder l'identifiant anonyme d'installation :
npm install @react-native-async-storage/async-storage
```

Pour les annonces vidéo, ajoutez **un** lecteur : `npx expo install expo-video` ou `npm install react-native-video`.

Aucun module natif dans ce paquet : fonctionne avec Expo (Expo Go compris) et React Native 0.70 ou plus récent.

## Utilisation

```jsx
import AsyncStorage from '@react-native-async-storage/async-storage';
import { EasyAdProvider, EasyAdView } from '@easyyad/react-native';

export default function App() {
  return (
    <EasyAdProvider appId="ea-app-…" packageName="com.exemple.app" storage={AsyncStorage}>
      <Feed />
    </EasyAdProvider>
  );
}

function Feed() {
  return (
    <>
      {/* … votre contenu … */}
      <EasyAdView zone="feed" />                       {/* native : image, titre, texte, bouton */}
      <EasyAdView zone="footer" variant="banner" />    {/* bandeau compact */}
    </>
  );
}
```

`packageName` doit être celui de l'application inscrite. Pour le lire tout seul : `Application.applicationId`
(`expo-application`) ou `DeviceInfo.getBundleId()` (`react-native-device-info`). Dans Expo Go, le package est celui
d'Expo : seules les annonces de test s'affichent (`testMode`).

### Tester

`<EasyAdProvider appId="ea-app-…" testMode>` : annonces factices, rien n'est compté. `onError` signale les demandes
refusées, par exemple `app_mismatch` quand le nom de package n'est pas celui de l'application inscrite.

### Les formats

| Format | Comment | Pour |
|---|---|---|
| Native, image ou vidéo | `<EasyAdView zone="feed" />` | un fil, une liste |
| Bandeau | `<EasyAdView zone="footer" variant="banner" sizes={['320x50']} />` | le bas d'un écran |
| Plein écran, à la demande | `useFullScreenAd('interstitial')` | entre deux niveaux ou deux écrans |
| À l'ouverture | `<EasyAdProvider appOpen={{ zone: 'open' }}>` | le lancement et le retour dans l'application |

`media` choisit le contenu : `"any"` (par défaut), `"image"`, `"video"` ou `"no_video"`.

### Vidéo

Depuis la version 1.4.2, `expo-video` ou `react-native-video` est branché tout seul dès qu'il est installé dans votre application :
rien d'autre à écrire. `video={false}` coupe les vidéos. Pour choisir vous-même le lecteur :

```jsx
import { VideoView, useVideoPlayer } from 'expo-video';
import { EasyAdProvider, expoVideo } from '@easyyad/react-native';
const video = expoVideo({ VideoView, useVideoPlayer });
// ou : import Video from 'react-native-video';  const video = reactNativeVideo(Video);

<EasyAdProvider appId="ea-app-…" packageName="com.exemple.app" storage={AsyncStorage} video={video}>
```

En plein écran, une vidéo peut passer en entier avec le son (60 secondes au plus) : la personne ferme après 5 secondes, sinon la
vidéo continue avec le bouton de l'annonceur. Le mode silencieux du téléphone est respecté et un bouton coupe le son. Dans
`EasyAdView`, les vidéos démarrent sans le son. Sans lecteur, aucune vidéo n'est demandée : vous
recevez des annonces avec image.

### Plein écran, quand vous l'appelez

```jsx
import { useFullScreenAd } from '@easyyad/react-native';

function Level({ onNext }) {
  const ad = useFullScreenAd('interstitial', { closeAfter: 5 });
  const finish = async () => {
    await ad.show();      // se termine à la fermeture ; rien ne s'affiche si aucune annonce n'est prête
    onNext();
  };
  return <Button title="Continuer" onPress={finish} />;
}
```

`show()` renvoie `{ shown, clicked, reason }` et ne lève jamais d'erreur. L'annonce suivante se charge toute seule.
Options : `media`, `adsInRow` (1 ou 2), `closeAfter` (15 s au plus), `minIntervalSeconds` (30), `preload`, `theme`, `onViewed`, `onPress`.

Le nombre d'annonces à la suite et l'attente avant de fermer se règlent sur la zone, dans votre espace : pas besoin de
republier l'application. Une valeur donnée dans le code passe avant.

Quand l'annonce promeut une application, son icône, son nom et sa note (`ad.app`) s'affichent, avec un bouton « Installer ».

### À l'ouverture de l'application

```jsx
<EasyAdProvider appId="ea-app-…" packageName="com.exemple.app" storage={AsyncStorage}
  appOpen={{ zone: 'open', minIntervalMinutes: 240, canShow: () => !isSubscriber }}>
```

| Option | Par défaut | Rôle |
|---|---|---|
| `onLaunch`, `onResume` | oui | Au lancement, au retour au premier plan |
| `minIntervalMinutes` | 240 | Temps entre deux publicités d'ouverture |
| `minBackgroundSeconds` | 30 | Absence minimum avant une publicité au retour |
| `skipFirstLaunches` | 1 | Premiers lancements sans publicité (demande `storage`) |
| `timeoutMs` | 3000 | Au-delà, l'application s'ouvre sans publicité |
| `canShow` | | Votre dernier mot (abonné, paiement en cours…) |

Jamais de publicité d'ouverture quand la personne revient d'une annonce.

### Votre propre design

```jsx
import { useEasyAd } from '@easyyad/react-native';

function MyAd() {
  const { ad, viewRef, open } = useEasyAd('feed');
  if (!ad) return null;
  return (
    <Pressable ref={viewRef} onPress={open}>
      <Text>{ad.label}</Text>{/* gardez la mention « Annonce » */}
      <Text>{ad.title}</Text>
      <Text>{ad.body}</Text>
    </Pressable>
  );
}
```

Posez `viewRef` sur le conteneur : c'est ce qui permet de compter la vue.

### Options de `<EasyAdView>`

| Option | Rôle |
|---|---|
| `zone` | Clé de l'emplacement (obligatoire) |
| `variant` | `"native"` (par défaut) ou `"banner"` |
| `media` | `"any"`, `"image"`, `"video"` ou `"no_video"` |
| `city` | ville de la personne, si votre application la connaît (ex. `"Bouaké"`) ; sinon EasyAd se sert de sa connexion |
| `sizes` | Tailles acceptées, ex. `['320x50']` : le visuel préparé par l'annonceur est montré tel quel |
| `theme` | `{ background, text, muted, accent, accentText, border, radius }` |
| `refreshSeconds` | Par défaut, le délai choisi par EasyAd (40 à 60 s). Un nombre plus grand l'allonge, `0` coupe la rotation |
| `active` | `false` quand l'écran est recouvert par un autre (voir « Rotation ») |
| `language`, `country` | Par défaut : la langue de l'appareil |
| `placeholder` | Élément affiché quand il n'y a pas d'annonce (rien par défaut) |
| `onAdLoaded`, `onNoFill`, `onPress` | Événements |

`<EasyAdProvider publicKey="pk_live_…" subId="user-42">` (compte revendeur) : votre identifiant pour cet utilisateur, pour suivre vos
gains dans le détail (par défaut `app`).

### Rotation

Tant que l'écran reste ouvert, l'annonce change toute seule après 40 à 60 secondes **passées à l'écran** : EasyAd choisit
le délai selon le type d'annonce, son budget et le nombre de campagnes en attente. Un emplacement hors de l'écran ou une
application en arrière-plan ne tourne pas. Quand rien d'autre ne correspond, l'annonce en place reste.

Avec React Navigation, un écran recouvert reste monté. Indiquez-le, pour que rien n'y soit compté :

```jsx
import { useIsFocused } from '@react-navigation/native';

<EasyAdView zone="feed" active={useIsFocused()} />
```

### Sans composant

```js
import { EasyAdClient } from '@easyyad/react-native';
const easyad = new EasyAdClient({ appId: 'ea-app-…', packageName: 'com.exemple.app' });
const ad = await easyad.fetchAd({ zone: 'feed', language: 'fr' });
// … affichez-la, puis quand la moitié est restée visible une seconde :
await easyad.markViewed(ad);
// … et après ad.refreshSeconds secondes à l'écran (null : pas de rotation) :
const next = await easyad.fetchAd({ zone: 'feed', rotation: true, exclude: [ad.id] });
if (next) { /* affichez next */ }        // null : gardez l'annonce en place
```

## Les règles

- **La mention reste visible** : « Annonce · EasyAd » (ou `ad.label` dans votre design).
- **Une vue = la moitié de l'annonce à l'écran pendant une seconde**, application au premier plan. Une seule fois
  par annonce affichée.
- **Plein écran : au bon moment.** Entre deux contenus, jamais pendant une action, un paiement ou un appel ; pas de
  récompense en échange d'une publicité.
- **Pas de clics forcés** ni de clics de votre part : le trafic suspect n'est pas payé et l'application peut être
  suspendue.
- **Vie privée** : le SDK n'envoie qu'un identifiant d'installation aléatoire, la langue et le
  nom de package de l'application, jamais l'identité de l'utilisateur.

Documentation complète : [easyyad.com/docs/mobile](https://easyyad.com/docs/mobile) · API :
[api.easyyad.com/docs](https://api.easyyad.com/docs) · Aide : support@easyyad.com
