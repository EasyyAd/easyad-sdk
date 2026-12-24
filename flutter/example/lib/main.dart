// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:easyyad_ads/easyyad_ads.dart';

void main() {
  // Votre application : EasyAd.init(appId: 'ea-app-…') avec l'identifiant de publisher.easyyad.com.
  // Ici, une clé de démonstration.
  EasyAd.init(publicKey: 'pk_test_demo12345678');
  // Publicité à l'ouverture : pas au premier lancement, et au plus une fois toutes les 4 heures
  runApp(MaterialApp(home: EasyAdAppOpen(zone: 'open', child: const Demo())));
}

class Demo extends StatefulWidget {
  const Demo({super.key});

  @override
  State<Demo> createState() => _DemoState();
}

class _DemoState extends State<Demo> {
  // Plein écran, chargé d'avance
  final _full = EasyAdFullScreen(zone: 'interstitial')..load();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('EasyAd')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Votre contenu…'),
          const SizedBox(height: 16),
          FilledButton(onPressed: () => _full.show(context), child: const Text('Publicité plein écran')),
          const SizedBox(height: 16),
          // Annonce native : image, titre, texte et bouton, aux couleurs de votre thème
          const EasyAdView(zone: 'feed'),
          const SizedBox(height: 16),
          // Bandeau compact
          const EasyAdView(zone: 'footer', variant: EasyAdVariant.banner),
          const SizedBox(height: 16),
          // Votre propre design
          EasyAdView(
            zone: 'feed',
            builder: (context, slot) => ListTile(
              title: Text(slot.ad.title),
              subtitle: Text('${slot.ad.label} · ${slot.ad.body}'),
              trailing: FilledButton(onPressed: slot.open, child: Text(slot.ad.cta ?? 'Voir')),
              onTap: slot.open,
            ),
          ),
        ],
      ),
    );
  }
}
