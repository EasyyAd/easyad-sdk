# @easyyad/react-native — publicités EasyAd pour React Native

Affichez des publicités [EasyAd](https://easyyad.com) dans votre application React Native ou Expo et touchez votre
part de ce que paient les annonceurs. Les annonces sont **natives** : elles prennent vos couleurs, ou votre propre
design. Une panne de notre côté ne casse jamais votre application.

> **English** — Show EasyAd ads in your React Native or Expo app and earn your share of what advertisers pay.
> Native ads that follow your colours or your own design; an outage on our side never breaks your app.
> Get your keys and zones on [partners.easyyad.com](https://partners.easyyad.com), then use `<EasyAdProvider>` and `<EasyAdView>`.

## Avant de commencer

1. Ouvrez un compte sur [partners.easyyad.com](https://partners.easyyad.com) et ajoutez votre application comme
   **plateforme**. Elle est vérifiée par l'équipe EasyAd.
2. Dans la plateforme, créez vos **emplacements** (par exemple `feed`, `footer`) et copiez votre **clé publique**
   (`pk_live_…`). La clé `pk_test_…` renvoie une annonce factice : de quoi tout essayer sans rien compter.
3. N'utilisez **jamais** la clé secrète (`sk_…`) dans une application : elle reste sur votre serveur.

## Installation

```bash
npm install @easyyad/react-native
# conseillé, pour garder l'identifiant anonyme d'installation :
npm install @react-native-async-storage/async-storage
```

Aucun module natif : fonctionne avec Expo (Expo Go compris) et React Native 0.70 ou plus récent.

## Utilisation

```jsx
import AsyncStorage from '@react-native-async-storage/async-storage';
import { EasyAdProvider, EasyAdView } from '@easyyad/react-native';

export default function App() {
  return (
    <EasyAdProvider publicKey="pk_live_…" storage={AsyncStorage}>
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
| `theme` | `{ background, text, muted, accent, accentText, border, radius }` |
| `refreshSeconds` | Intervalle entre deux annonces (60 par défaut, 30 au moins) |
| `language`, `country` | Par défaut : la langue de l'appareil |
| `placeholder` | Élément affiché quand il n'y a pas d'annonce (rien par défaut) |
| `onAdLoaded`, `onNoFill`, `onPress` | Événements |

`<EasyAdProvider subId="user-42">` : votre identifiant pour cette application ou cet utilisateur, pour suivre vos
gains dans le détail (par défaut `app`).

### Sans composant

```js
import { EasyAdClient } from '@easyyad/react-native';
const easyad = new EasyAdClient({ publicKey: 'pk_live_…' });
const ad = await easyad.fetchAd({ zone: 'feed', language: 'fr' });
// … affichez-la, puis quand la moitié est restée visible une seconde :
await easyad.markViewed(ad);
```

## Les règles

- **La mention reste visible** : « Annonce · EasyAd » (ou `ad.label` dans votre design).
- **Une vue = la moitié de l'annonce à l'écran pendant une seconde**, application au premier plan. Une seule fois
  par annonce affichée.
- **Pas de clics forcés** ni de clics de votre part : le trafic suspect n'est pas payé et la plateforme peut être
  suspendue.
- **Vie privée** : le SDK n'envoie qu'un identifiant d'installation aléatoire, jamais l'identité de l'utilisateur.

Documentation complète : [easyyad.com/docs/mobile](https://easyyad.com/docs/mobile) · API :
[api.easyyad.com/docs](https://api.easyyad.com/docs) · Aide : support@easyyad.com
