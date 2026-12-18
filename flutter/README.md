# easyyad_ads — publicités EasyAd pour Flutter

Affichez des publicités [EasyAd](https://easyyad.com) dans votre application Flutter (Android et iOS) et touchez
votre part de ce que paient les annonceurs. Les annonces sont **natives** : elles prennent les couleurs de votre
thème, ou votre propre design. Une panne de notre côté ne casse jamais votre application.

> **English** — Show EasyAd ads in your Flutter app (Android and iOS) and earn your share of what advertisers pay.
> Native ads that follow your theme or your own design; an outage on our side never breaks your app.
> Get your keys and zones on [partners.easyyad.com](https://partners.easyyad.com), then use `EasyAd.init` and `EasyAdView`.

## Avant de commencer

1. Ouvrez un compte sur [partners.easyyad.com](https://partners.easyyad.com) et ajoutez votre application comme
   **plateforme**. Elle est vérifiée par l'équipe EasyAd.
2. Dans la plateforme, créez vos **emplacements** (par exemple `feed`, `footer`) et copiez votre **clé publique**
   (`pk_live_…`). La clé `pk_test_…` renvoie une annonce factice : de quoi tout essayer sans rien compter.
3. N'utilisez **jamais** la clé secrète (`sk_…`) dans une application : elle reste sur votre serveur.

## Installation

```bash
flutter pub add easyyad_ads
```

Flutter 3.27 ou plus récent. Sur Android, pour ouvrir la page de l'annonceur dans le navigateur (Android 11+),
ajoutez dans `android/app/src/main/AndroidManifest.xml`, à l'intérieur de `<manifest>` :

```xml
<queries>
  <intent>
    <action android:name="android.intent.action.VIEW" />
    <data android:scheme="https" />
  </intent>
</queries>
```

## Utilisation

```dart
import 'package:easyyad_ads/easyyad_ads.dart';

void main() {
  EasyAd.init(publicKey: 'pk_live_…');      // une fois, au démarrage
  runApp(const MyApp());
}

// Où vous voulez dans vos écrans :
const EasyAdView(zone: 'feed');                                   // native : image, titre, texte, bouton
const EasyAdView(zone: 'footer', variant: EasyAdVariant.banner);  // bandeau compact
```

### Votre propre design

```dart
EasyAdView(
  zone: 'feed',
  builder: (context, slot) => ListTile(
    title: Text(slot.ad.title),
    subtitle: Text('${slot.ad.label} · ${slot.ad.body}'),   // gardez la mention « Annonce »
    onTap: slot.open,
  ),
)
```

La vue est comptée automatiquement : il suffit que l'annonce soit à l'écran.

### Options

| Option | Rôle |
|---|---|
| `zone` | Clé de l'emplacement (obligatoire) |
| `variant` | `EasyAdVariant.native` (par défaut) ou `EasyAdVariant.banner` |
| `style` | `EasyAdStyle(background:, text:, muted:, accent:, accentText:, border:, radius:)` |
| `refresh` | Intervalle entre deux annonces (60 s par défaut, 30 s au moins) |
| `language`, `country` | Par défaut : la langue de l'appareil |
| `placeholder` | Widget affiché quand il n'y a pas d'annonce (rien par défaut) |
| `onAdLoaded`, `onNoFill`, `onTap` | Événements |

`EasyAd.init(subId: 'user-42')` : votre identifiant pour cette application ou cet utilisateur, pour suivre vos
gains dans le détail (par défaut `app`).

### Sans widget

```dart
final ad = await EasyAd.client.fetchAd(zone: 'feed', language: 'fr');
if (ad != null) {
  // … affichez-la, puis quand la moitié est restée visible une seconde :
  await EasyAd.client.markViewed(ad);
}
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
