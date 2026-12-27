# easyyad_ads — publicités EasyAd pour Flutter

Affichez des publicités [EasyAd](https://easyyad.com) dans votre application Flutter (Android et iOS) et touchez
votre part de ce que paient les annonceurs. Les annonces sont **natives** : elles prennent les couleurs de votre
thème, ou votre propre design. Une panne de notre côté ne casse jamais votre application.

> **English** — Show EasyAd ads in your Flutter app (Android and iOS) and earn your share of what advertisers pay.
> Native ads that follow your theme or your own design; an outage on our side never breaks your app.
> Native, banner, video, full-screen (interstitial) and app-open formats.
> Add your app and create zones on [publisher.easyyad.com](https://publisher.easyyad.com), then use `EasyAd.init` and `EasyAdView`.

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

## Les formats

| Format | Comment | Pour |
|---|---|---|
| Native, image ou vidéo | `EasyAdView(zone: 'feed')` | un fil, une liste |
| Bandeau | `EasyAdView(zone: 'footer', variant: EasyAdVariant.banner, sizes: ['320x50'])` | le bas d'un écran |
| Plein écran, à la demande | `EasyAdFullScreen(zone: 'interstitial')` | entre deux niveaux ou deux écrans |
| À l'ouverture | `EasyAdAppOpen(zone: 'open', child: …)` | le lancement et le retour dans l'application |

`media` choisit le contenu : `EasyAdMedia.any` (par défaut), `image`, `video` ou `noVideo`.

## Utilisation

```dart
import 'package:easyyad_ads/easyyad_ads.dart';

void main() {
  EasyAd.init(appId: 'ea-app-…');      // une fois, au démarrage
  runApp(const MyApp());
}

// Où vous voulez dans vos écrans :
const EasyAdView(zone: 'feed');                                   // native : image, titre, texte, bouton
const EasyAdView(zone: 'footer', variant: EasyAdVariant.banner);  // bandeau compact
```

### Ville

Si votre application connaît la ville de la personne (compte, livraison…), donnez-la avec `city: 'Bouaké'` : les annonces de sa
ville passent en priorité. Sinon, EasyAd se sert de sa connexion.

### Vidéo

Rien à ajouter : une annonce native montre la vidéo de l'annonceur quand il y en a une. Elle démarre sans le son, avec un
bouton pour l'activer. En plein écran, une vidéo peut passer en entier avec le son (60 secondes au plus) : la personne ferme après
5 secondes, sinon la vidéo continue avec le bouton de l'annonceur. Pour utiliser votre propre lecteur : `EasyAdVideoPlayer.builder = (context, request) => …`.

### Plein écran, quand vous l'appelez

```dart
final ad = EasyAdFullScreen(zone: 'interstitial')..load();   // chargée d'avance

Future<void> finishLevel() async {
  await ad.show(context);     // se termine à la fermeture ; rien ne s'affiche si aucune annonce n'est prête
  goToNextLevel();
}
```

`show()` renvoie `shown`, `clicked` et `reason`, et ne lève jamais d'erreur. Options : `media`, `adsInRow`
(1 ou 2), `closeAfter` (15 s au plus), `minInterval` (30 s), `preload`, `style`, `onViewed`, `onTap`.

Le nombre d'annonces à la suite et l'attente avant de fermer se règlent sur la zone, dans votre espace : pas besoin de
republier l'application. Une valeur donnée dans le code passe avant.

Quand l'annonce promeut une application, son icône, son nom et sa note (`ad.app`) s'affichent, avec un bouton « Installer ».

### Tester

`EasyAd.init(appId: 'ea-app-…', testMode: true)` : annonces factices, rien n'est compté. `onError` signale les demandes
refusées, par exemple `app_mismatch` quand le nom de package n'est pas celui de l'application inscrite.

### À l'ouverture de l'application

```dart
MaterialApp(
  home: EasyAdAppOpen(
    zone: 'open',
    canShow: () => !isSubscriber,
    child: const HomePage(),
  ),
)
```

| Option | Par défaut | Rôle |
|---|---|---|
| `onLaunch`, `onResume` | oui | Au lancement, au retour au premier plan |
| `minInterval` | 4 h | Temps entre deux publicités d'ouverture |
| `minBackground` | 30 s | Absence minimum avant une publicité au retour |
| `skipFirstLaunches` | 1 | Premiers lancements sans publicité |
| `timeout` | 3 s | Au-delà, l'application s'ouvre sans publicité |
| `canShow` | | Votre dernier mot (abonné, paiement en cours…) |

Jamais de publicité d'ouverture quand la personne revient d'une annonce.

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
| `refresh` | Par défaut, le délai choisi par EasyAd (40 à 60 s). Une durée plus longue l'allonge, `Duration.zero` coupe la rotation |
| `language`, `country` | Par défaut : la langue de l'appareil |
| `placeholder` | Widget affiché quand il n'y a pas d'annonce (rien par défaut) |
| `onAdLoaded`, `onNoFill`, `onTap` | Événements |

`EasyAd.init(publicKey: …, subId: 'user-42')` (compte revendeur) : votre identifiant pour cet utilisateur, pour suivre
vos gains dans le détail (par défaut `app`).

### Rotation

Tant que l'écran reste ouvert, l'annonce change toute seule après 40 à 60 secondes **passées à l'écran** : EasyAd choisit
le délai selon le type d'annonce, son budget et le nombre de campagnes en attente. Un emplacement hors de l'écran,
recouvert par une autre page, ou une application en arrière-plan ne tourne pas. Quand rien d'autre ne correspond,
l'annonce en place reste.

### Sans widget

```dart
final ad = await EasyAd.client.fetchAd(zone: 'feed', language: 'fr');
if (ad != null) {
  // … affichez-la, puis quand la moitié est restée visible une seconde :
  await EasyAd.client.markViewed(ad);
  // … et après ad.refresh à l'écran (null : pas de rotation) :
  final next = await EasyAd.client.fetchAd(zone: 'feed', rotation: true, exclude: [if (ad.id != null) ad.id!]);
  // next null : gardez l'annonce en place
}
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
