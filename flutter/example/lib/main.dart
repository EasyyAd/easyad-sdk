// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:easyyad_ads/easyyad_ads.dart';

void main() {
  // Clé publique de votre plateforme (partners.easyyad.com). pk_test_… renvoie une annonce factice.
  EasyAd.init(publicKey: 'pk_test_demo12345678');
  runApp(const MaterialApp(home: Demo()));
}

class Demo extends StatelessWidget {
  const Demo({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('EasyAd')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Votre contenu…'),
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
