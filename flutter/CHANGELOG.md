## 1.4.2

- Même version que le SDK React Native, sans changement pour Flutter.
- Version aligned with the React Native SDK; no change for Flutter.

## 1.4.1

- Zone réglée sur deux annonces : si `show()` suit de près le chargement, la deuxième annonce est attendue (1,5 seconde au
  plus) au lieu d'être oubliée.
- Zones set to two ads in a row: `show()` now waits briefly for the second ad when it is still loading.

## 1.4.0

- Plein écran : une vidéo peut passer en entier, avec le son (60 secondes au plus). La personne ferme après 5 secondes ;
  sinon la vidéo continue, avec le bouton de l'annonceur. Un bouton coupe le son.
- La vidéo ou l'image à la forme de l'écran est choisie toute seule (9:16, 16:9, 1:1) : `EasyAdVideo.sources`,
  `EasyAdAd.imageSources`. En hauteur, elle prend tout l'écran.
- Commandes du plein écran : icône du son (actif ou coupé) ; « Fermer » et sa croix, puis le texte se replie.
- `city` : la ville de la personne, si votre application la connaît.
- Une vidéo illisible laisse sa place à l'image, et la vue est comptée au prix de l'image.
- Full-screen videos can play in full with sound; the best shape for the screen is picked automatically; `city` option.

## 1.3.0

- Rotation : le délai vient d'EasyAd (40 à 60 s selon l'annonce) et ne compte que le temps passé à l'écran.
- L'annonce suivante est différente de celle en place ; quand rien d'autre ne correspond, l'annonce en place reste.
- Rien n'est compté ni changé sur une page recouverte par une autre.
- `refresh: Duration.zero` coupe la rotation. `EasyAdAd.refresh` et `fetchAd(rotation: true)` pour votre propre affichage.
- Ads now rotate after 40 to 60 seconds actually spent on screen; the delay is chosen by EasyAd.

## 1.2.0

- `EasyAd.init(appId: …)` : applications inscrites dans publisher.easyyad.com, sans compte revendeur.
- Le nom de package est envoyé avec chaque demande : une zone ne marche que dans l'application inscrite.
- Plein écran : nouvelle mise en page, deux annonces à la suite si la zone le demande, réglages (`adsInRow`,
  `closeAfter`) modifiables depuis votre espace sans republier l'application.
- Annonces d'applications : icône, nom et note de la fiche Google Play ou App Store (`EasyAdAd.app`).
- `onError` signale les demandes refusées (`app_mismatch`, `app_zone_required`…).
- App IDs, package check, two ads in a row, app-install ads and a new full-screen layout.

## 1.1.0

- `EasyAdFullScreen` : publicité plein écran (image ou vidéo) affichée quand vous l'appelez.
- `EasyAdAppOpen` : publicité à l'ouverture de l'application, avec des garde-fous (premiers lancements, intervalle,
  jamais au retour d'une annonce).
- Vidéo dans `EasyAdView`, choix du contenu avec `media`, visuels de bannière avec `sizes`.
- Full-screen and app-open ads, video, `media` and `sizes` options.

## 1.0.0

- Première version : `EasyAd.init`, `EasyAdView` (natif, bandeau ou votre propre design), `EasyAdClient`
  (`fetchAd`, `markViewed`), vue comptée quand la moitié de l'annonce est à l'écran pendant une seconde.
- Les liens écrits par l'annonceur s'affichent avec leur texte d'origine.
- First release: `EasyAd.init`, `EasyAdView` (native, banner or your own design), `EasyAdClient`, view counting.
