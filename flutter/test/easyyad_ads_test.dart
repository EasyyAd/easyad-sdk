import 'dart:convert';

import 'package:easyyad_ads/easyyad_ads.dart';
import 'package:easyyad_ads/src/visibility.dart' show AdRotation;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:visibility_detector/visibility_detector.dart';

const ad = {
  'id': 'ad_1',
  'token': 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
  'label': 'Annonce',
  'format': 'native',
  'title': 'Wave',
  'body': 'Envoyez de l’argent',
  'image_url': null,
  'cta': 'Découvrir',
  'click_url': 'https://go.easyyad.com/r/abc',
  'expires_at': '2030-01-01T00:00:00Z',
};

class Calls {
  final List<http.Request> list = [];
  Iterable<http.Request> get views => list.where((r) => r.url.path.endsWith('/views'));
}

EasyAdClient client(Calls calls, Future<http.Response> Function(http.Request r) handler, {String key = 'pk_live_abcdefgh123', void Function(Object)? onError}) {
  return EasyAdClient(
    packageName: 'com.exemple.app',
    publicKey: key,
    subId: 'user-42',
    storage: MemoryEasyAdStorage(),
    httpClient: MockClient((r) {
      calls.list.add(r);
      return handler(r);
    }),
    platform: 'android',
    onError: onError,
  );
}

http.Response json(Object body, [int status = 200, Map<String, String> headers = const {}]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json', ...headers});

void main() {
  test('refuse une clé secrète ou invalide', () {
    expect(() => EasyAdClient(publicKey: 'sk_live_abcdefgh123', storage: MemoryEasyAdStorage()), throwsArgumentError);
    expect(() => EasyAdClient(publicKey: 'pk_live_abcdefgh123', subId: 'é', storage: MemoryEasyAdStorage()), throwsArgumentError);
    expect(EasyAdClient(publicKey: 'pk_test_abcdefgh123', storage: MemoryEasyAdStorage()).isTest, isTrue);
  });

  test('demande une annonce avec zone, sous-identifiant, langue et visiteur anonyme stable', () async {
    final calls = Calls();
    final c = client(calls, (_) async => json({'ad': ad}));
    final a = await c.fetchAd(zone: 'feed', language: 'fr_ci', country: 'ci', exclude: ['ad_9']);
    expect(a!.title, 'Wave');
    expect(a.clickUrl, 'https://go.easyyad.com/r/abc');
    final q = calls.list.first.url.queryParameters;
    expect(calls.list.first.url.path, '/api/v1/reseller/ads');
    expect(q['zone'], 'feed');
    expect(q['sub_id'], 'user-42');
    expect(q['language'], 'fr-CI');
    expect(q['country'], 'CI');
    expect(q['exclude'], 'ad_9');
    expect(q['user_agent'], 'EasyAdSDK-Flutter/1.4.2 (android)');
    expect(q['visitor'], matches(RegExp(r'^v_[0-9a-f]{32}$')));
    expect(calls.list.first.headers['Authorization'], 'Bearer pk_live_abcdefgh123');
    await c.fetchAd(zone: 'feed');
    expect(calls.list[1].url.queryParameters['visitor'], q['visitor']);
  });

  test('pas d’annonce, panne ou lien non sécurisé : null, jamais d’exception', () async {
    final errors = <Object>[];
    for (final h in <Future<http.Response> Function(http.Request)>[
      (_) async => json({'ad': null, 'reason': 'no_fill'}),
      (_) async => json({'message': 'boom'}, 500),
      (_) async => throw Exception('réseau'),
      (_) async => json({'ad': {...ad, 'click_url': 'http://insecure'}}),
    ]) {
      expect(await client(Calls(), h, onError: errors.add).fetchAd(zone: 'feed'), isNull);
    }
    expect(errors.length, 2);
  });

  test('trop de demandes : le client attend le délai indiqué', () async {
    final calls = Calls();
    final c = client(calls, (_) async => json({}, 429, {'retry-after': '120'}));
    expect(await c.fetchAd(zone: 'feed'), isNull);
    expect(await c.fetchAd(zone: 'feed'), isNull);
    expect(calls.list.length, 1);
  });

  test('une vue n’est envoyée qu’une fois', () async {
    final calls = Calls();
    final c = client(calls, (r) async => r.url.path.endsWith('/views') ? json({'counted': true}) : json({'ad': ad}));
    final a = (await c.fetchAd(zone: 'feed'))!;
    expect(await c.markViewed(a), isTrue);
    expect(await c.markViewed(a), isFalse);
    expect(calls.views.length, 1);
    expect(jsonDecode(calls.views.first.body), {'token': ad['token']});
  });

  test('rotation : le délai d’EasyAd, allongé ou coupé par l’application, jamais raccourci', () {
    expect(AdRotation(const Duration(seconds: 45), null).every, const Duration(seconds: 45));
    expect(AdRotation(const Duration(seconds: 45), const Duration(seconds: 30)).every, const Duration(seconds: 45));
    expect(AdRotation(const Duration(seconds: 45), const Duration(seconds: 90)).every, const Duration(seconds: 90));
    expect(AdRotation(const Duration(seconds: 45), Duration.zero).every, isNull);
    expect(AdRotation(null, null).every, isNull);
  });

  test('règle de visibilité : la moitié pendant une seconde, au premier plan', () {
    var n = 0;
    final t = ViewTracker(() => n++);
    final t0 = DateTime(2026);
    t.sample(0.6, now: t0);
    t.sample(0.6, now: t0.add(const Duration(milliseconds: 900)), active: false);
    t.sample(0.6, now: t0.add(const Duration(milliseconds: 1000)));
    t.sample(0.6, now: t0.add(const Duration(milliseconds: 1900)));
    expect(n, 0);
    t.sample(0.6, now: t0.add(const Duration(milliseconds: 2100)));
    t.sample(0.9, now: t0.add(const Duration(seconds: 5)));
    expect(n, 1);
    expect(visibleFraction(0, 700, 400, 200, 400, 800), 0.5);
  });

  testWidgets('EasyAdView affiche l’annonce, compte la vue une fois, puis tourne', (tester) async {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    final calls = Calls();
    var fill = true;
    Map<String, Object?>? next;
    final c = client(calls, (r) async => r.url.path.endsWith('/views') ? json({'counted': true}) : json({'ad': fill ? {...ad, 'refresh_seconds': 40} : (next == null ? null : {...next, 'refresh_seconds': 40})}));
    EasyAd.client = c;
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Center(child: SizedBox(width: 360, child: EasyAdView(zone: 'feed'))))));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(find.text('Annonce · EasyAd'), findsOneWidget);
    expect(find.text('Wave'), findsOneWidget);
    expect(find.text('Découvrir'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    expect(calls.views.length, 1);

    Future<void> spend(int seconds) async {
      await tester.pump(Duration(seconds: seconds));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }

    // 40 secondes à l'écran : la suivante est demandée, sans celle en place ; rien de neuf, l'annonce reste
    fill = false;
    int served() => calls.list.where((r) => r.url.path.endsWith('/ads')).length;
    expect(served(), 1);
    await spend(30);
    expect(served(), 1);
    await spend(12);
    expect(served(), 2);
    expect(calls.list.last.url.queryParameters['rotation'], '1');
    expect(calls.list.last.url.queryParameters['exclude'], ad['id']);
    expect(find.text('Wave'), findsOneWidget);
    // Puis de moins en moins souvent
    await spend(42);
    expect(served(), 2);
    next = {...ad, 'id': 'ad_2', 'token': 'b' * 32, 'title': 'Djamo', 'image_url': null};
    await spend(42);
    expect(served(), 3);
    expect(find.text('Djamo'), findsOneWidget);
    expect(find.text('Wave'), findsNothing);
    await spend(2);
    expect(calls.views.length, 2);

    // Page recouverte par une autre : plus rien ne tourne
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('dessus'))));
    await tester.pumpAndSettle();
    final before = served();
    await spend(120);
    expect(served(), before);
    await tester.pumpWidget(const SizedBox());
  });

  test('les liens écrits par l’annonceur s’affichent avec leur texte d’origine', () {
    final a = EasyAdAd.fromJson({...ad, 'body': 'Allez sur https://go.easyyad.com/r/xyz', 'body_links': [{'text': 'wave.com', 'url': 'https://go.easyyad.com/r/xyz'}]})!;
    expect(a.body, 'Allez sur wave.com');
  });

  testWidgets('votre propre design avec builder', (tester) async {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    final c = client(Calls(), (_) async => json({'ad': ad}));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: EasyAdView(zone: 'feed', client: c, builder: (_, slot) => Text('Mon design : ${slot.ad.title}')))));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(find.text('Mon design : Wave'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
