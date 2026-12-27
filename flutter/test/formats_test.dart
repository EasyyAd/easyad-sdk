import 'dart:convert';

import 'package:easyyad_ads/easyyad_ads.dart';
import 'package:easyyad_ads/src/app_open_policy.dart';
import 'package:easyyad_ads/src/full_screen.dart' show easyAdCloseDelay;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:visibility_detector/visibility_detector.dart';

int _n = 0;
final List<http.Request> calls = [];
Map<String, dynamic> extra = {};
Map<String, dynamic>? refusal;
int get views => calls.where((r) => r.url.path.endsWith('/views')).length;

Map<String, dynamic> raw() => {
      'id': 'ad', 'token': '${++_n}'.padLeft(32, 'x'), 'label': 'Annonce', 'title': 'Wave', 'body': 'Envoyez', 'image_url': null, 'cta': 'Découvrir',
      'click_url': 'https://go.easyyad.com/r/abc', 'expires_at': '2099-01-01T00:00:00Z', ...extra,
    };

EasyAdClient client({EasyAdStorage? storage, Duration delay = Duration.zero, String? appId, bool testMode = false, void Function(Object)? onError}) => EasyAdClient(
      publicKey: appId == null ? 'pk_live_abcdefgh123' : null,
      appId: appId,
      testMode: testMode,
      onError: onError,
      packageName: 'com.exemple.app',
      storage: storage ?? MemoryEasyAdStorage(),
      httpClient: MockClient((r) async {
        calls.add(r);
        if (delay > Duration.zero) await Future<void>.delayed(delay);
        return http.Response(jsonEncode(r.url.path.endsWith('/views') ? {'counted': true} : (refusal ?? {'ad': raw()})), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      }),
    );

Finder get closeButton => find.byKey(const Key('easyad-close'));

void main() {
  setUp(() {
    calls.clear();
    extra = {};
    refusal = null;
    EasyAdFullScreen.reset();
    EasyAdVideoPlayer.builder = null;
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });

  late BuildContext ctx;
  Future<void> host(WidgetTester t) => t.pumpWidget(MaterialApp(home: Builder(builder: (c) {
        ctx = c;
        return const Scaffold(body: Text('Jeu'));
      })));

  test('identifiant d’application : ses propres adresses, le nom de package, et les refus signalés', () async {
    const id = 'ea-app-abcdefghij0123456789';
    final errors = <Object>[];
    final c = client(appId: id, testMode: true, onError: errors.add);
    final ad = (await c.fetchAd(zone: 'z'))!;
    final r = calls.single;
    expect(r.url.path, endsWith('/app/ads'));
    expect(r.headers['X-EasyAd-App'], id);
    expect(r.headers.containsKey('Authorization'), isFalse);
    expect(r.url.queryParameters['package'], 'com.exemple.app');
    expect(r.url.queryParameters['test'], '1');
    expect(r.url.queryParameters.containsKey('sub_id'), isFalse);
    expect(await c.markViewed(ad), isTrue);
    expect(calls.last.url.path, endsWith('/app/views'));
    refusal = {'ad': null, 'reason': 'app_mismatch', 'message': 'Mauvais package'};
    expect(await c.fetchAd(zone: 'z'), isNull);
    expect((errors.single as EasyAdException).code, 'app_mismatch');
    refusal = {'ad': null, 'reason': 'no_fill', 'message': 'Rien'};
    expect(await c.fetchAd(zone: 'z'), isNull);
    expect(errors, hasLength(1));
    expect(() => EasyAdClient(storage: MemoryEasyAdStorage()), throwsArgumentError);
    expect(() => EasyAdClient(appId: id, publicKey: 'pk_live_abcdefgh123', storage: MemoryEasyAdStorage()), throwsArgumentError);
    expect(() => EasyAdClient(appId: 'com.exemple.app', storage: MemoryEasyAdStorage()), throwsArgumentError);
  });

  testWidgets('deux annonces à la suite, réglées par la zone, avec la fiche de l’application', (t) async {
    await host(t);
    extra = {
      'id': null, 'settings': {'ads_count': 2, 'close_after_seconds': 2},
      'app': {'store': 'google_play', 'name': 'Wave Mobile', 'icon': null, 'rating': 4.6},
    };
    final ad = EasyAdFullScreen(zone: 'inter', client: client(), language: 'fr', preload: false);
    expect(await ad.load(), isTrue);
    await t.pump();
    expect(calls.where((r) => r.url.path.endsWith('/ads')), hasLength(2));
    EasyAdFullScreenResult? res;
    ad.show(ctx).then((r) => res = r);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Annonce 1 sur 2'), findsOneWidget);
    expect(find.textContaining('Wave Mobile · '), findsOneWidget);
    expect(find.textContaining(' 4,6 · Google Play'), findsOneWidget);
    // Retour impossible avant la fin du compte à rebours
    await t.binding.handlePopRoute();
    await t.pump();
    expect(find.text('Annonce 1 sur 2'), findsOneWidget);
    for (var i = 0; i < 9; i++) {
      await t.pump(const Duration(milliseconds: 250));
    }
    expect(views, 1);
    expect(find.bySemanticsLabel('Annonce suivante'), findsOneWidget);
    await t.tap(closeButton);
    await t.pump();
    expect(find.text('Annonce 2 sur 2'), findsOneWidget);
    expect(res, isNull);
    for (var i = 0; i < 9; i++) {
      await t.pump(const Duration(milliseconds: 250));
    }
    expect(views, 2);
    expect(find.bySemanticsLabel('Fermer la publicité'), findsOneWidget);
    await t.tap(closeButton);
    await t.pumpAndSettle();
    expect(res!.shown, isTrue);
    expect(find.text('Jeu'), findsOneWidget);
  });

  testWidgets('show() juste après le chargement : la deuxième annonce, encore en route, est attendue ; une seule si la zone dit une', (t) async {
    await host(t);
    extra = {'id': null, 'settings': {'ads_count': 2, 'close_after_seconds': 0}};
    final ad = EasyAdFullScreen(zone: 'inter', client: client(), language: 'fr', preload: false);
    ad.load().then((_) => ad.show(ctx));                       // aucun temps entre les deux
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Annonce 1 sur 2'), findsOneWidget);
    await t.tap(closeButton);
    await t.pump();
    await t.tap(closeButton);
    await t.pumpAndSettle();
    expect(find.text('Jeu'), findsOneWidget);

    EasyAdFullScreen.reset();
    calls.clear();
    extra = {'id': null, 'settings': {'ads_count': 1, 'close_after_seconds': 0}};
    final one = EasyAdFullScreen(zone: 'inter', client: client(), language: 'fr', preload: false);
    await one.load();
    one.show(ctx);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('sur 2'), findsNothing);
    expect(calls.where((r) => r.url.path.endsWith('/ads')), hasLength(1));
    await t.tap(closeButton);
    await t.pumpAndSettle();
    expect(find.text('Jeu'), findsOneWidget);
  });

  test('média, tailles, vidéo et visuel', () async {
    extra = {
      'video': {'url': 'https://cdn/v.mp4', 'gif': false, 'start': 2.5, 'end': 12},
      'creative': {'url': 'https://cdn/b.gif', 'w': 320, 'h': 50},
    };
    final ad = (await client().fetchAd(zone: 'z', media: EasyAdMedia.video, sizes: ['320x50', 'x']))!;
    expect(calls.single.url.queryParameters['media'], 'video');
    expect(calls.single.url.queryParameters['sizes'], '320x50');
    expect(ad.video!.start, const Duration(milliseconds: 2500));
    expect(ad.creative!.width, 320);
    extra = {'video': {'url': 'http://cdn/v.mp4'}, 'creative': {'url': 'https://x', 'w': 0, 'h': 1}};
    final b = (await client().fetchAd(zone: 'z'))!;
    expect(b.video, isNull);
    expect(b.creative, isNull);
    expect(easyAdCloseDelay(const Duration(minutes: 1)), const Duration(seconds: 15));
  });

  testWidgets('plein écran : compte à rebours, vue, clic, fermeture, intervalle', (t) async {
    await host(t);
    final ad = EasyAdFullScreen(zone: 'inter', client: client(), closeAfter: const Duration(seconds: 2), language: 'fr');
    expect((await ad.show(ctx)).reason, EasyAdNotShown.notReady);
    await t.pump();
    expect(ad.isReady, isTrue);
    EasyAdFullScreenResult? res;
    ad.show(ctx).then((r) => res = r);
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(find.text('Wave'), findsOneWidget);
    expect((await EasyAdFullScreen(zone: 'b', client: client()).show(ctx)).reason, EasyAdNotShown.busy);
    // Le bouton retour ne ferme pas avant la fin du compte à rebours
    await t.binding.handlePopRoute();
    await t.tap(closeButton, warnIfMissed: false);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Wave'), findsOneWidget);
    expect(views, 0);
    for (var i = 0; i < 9; i++) {
      await t.pump(const Duration(milliseconds: 250));
    }
    expect(views, 1);
    await t.tap(find.byKey(const Key('easyad-cta')));
    await t.tap(closeButton);
    await t.pumpAndSettle();
    expect(find.text('Wave'), findsNothing);
    expect(res!.shown, isTrue);
    expect(res!.clicked, isTrue);
    expect((await ad.show(ctx)).reason, EasyAdNotShown.tooSoon);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('vidéo plein écran : vue après le démarrage, son, fin, échec', (t) async {
    extra = {'video': {'url': 'https://cdn/v.mp4', 'gif': false}};
    EasyAdVideoRequest? v;
    EasyAdVideoPlayer.builder = (_, r) {
      v = r;
      return const Text('VIDEO');
    };
    await host(t);
    final ad = EasyAdFullScreen(zone: 'inter', client: client(), media: EasyAdMedia.video, closeAfter: const Duration(seconds: 15));
    await ad.load();
    ad.show(ctx);
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(find.text('VIDEO'), findsOneWidget);
    expect(v!.muted, isTrue);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 250));
    }
    expect(views, 0);
    v!.onReady!();
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 250));
    }
    expect(views, 1);
    await t.tap(find.byKey(const Key('easyad-sound')));
    await t.pump();
    expect(v!.muted, isFalse);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump();
    expect(v!.paused, isTrue);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    v!.onEnd!();
    await t.pump();
    await t.tap(closeButton);
    await t.pumpAndSettle();
    expect(find.text('VIDEO'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('vidéo entière : forme de l\'écran, son actif, elle continue après le délai, échec au prix de l\'image', (t) async {
    t.view.physicalSize = const Size(1080, 2160);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    extra = {
      'image_sources': [{'url': 'https://cdn/i916.jpg', 'ratio': '9:16', 'w': 1080, 'h': 1920}],
      'video': {'url': 'https://cdn/v.mp4', 'gif': false, 'start': 0, 'end': 45, 'sound': true, 'sources': [{'url': 'https://cdn/v916.mp4', 'ratio': '9:16', 'w': 720, 'h': 1280}, {'url': 'http://non', 'ratio': '1:1', 'w': 1, 'h': 1}]},
    };
    EasyAdVideoRequest? v;
    EasyAdVideoPlayer.builder = (_, r) {
      v = r;
      return const Text('VIDEO');
    };
    await host(t);
    final c = client();
    final ad = EasyAdFullScreen(zone: 'inter', client: c, closeAfter: const Duration(seconds: 1), city: ' Bouaké ');
    await ad.load();
    expect(calls.last.url.queryParameters['city'], 'Bouaké');
    ad.show(ctx);
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(v!.url, 'https://cdn/v916.mp4');
    expect(v!.muted, isFalse);
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 250));
    }
    expect(v!.paused, isFalse);
    expect(find.text('VIDEO'), findsOneWidget);
    expect(find.byKey(const Key('easyad-cta')), findsOneWidget);
    v!.onError!();
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 250));
    }
    expect(t.takeException(), isNull);
    await t.tap(closeButton);
    await t.pumpAndSettle();
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('dans la page : vidéo native, bandeau sans vidéo, visuel de bannière', (t) async {
    extra = {'video': {'url': 'https://cdn/v.mp4', 'gif': false}};
    EasyAdVideoRequest? v;
    EasyAdVideoPlayer.builder = (_, r) {
      v = r;
      return const Text('VIDEO');
    };
    Future<void> show(Widget w) async {
      await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: SizedBox(width: 360, child: w)))));
      await t.pump();
      await t.pump();
    }

    await show(EasyAdView(key: const Key('a'), zone: 'feed', client: client()));
    expect(calls.last.url.queryParameters['media'], 'any');
    expect(find.text('VIDEO'), findsOneWidget);
    v!.onError!();
    await t.pump();
    expect(find.text('VIDEO'), findsNothing);
    extra = {'creative': {'url': 'https://cdn/b.gif', 'w': 728, 'h': 90}};
    await show(EasyAdView(key: const Key('b'), zone: 'b', client: client(), variant: EasyAdVariant.banner, sizes: const ['728x90']));
    expect(calls.last.url.queryParameters['media'], 'no_video');
    expect(t.getSize(find.byType(AspectRatio)).width, 360);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });

  test('règles d’ouverture', () async {
    var now = DateTime(2026, 1, 1);
    final s = MemoryEasyAdStorage();
    EasyAdAppOpenPolicy p() => EasyAdAppOpenPolicy(storage: s, minInterval: const Duration(hours: 1), now: () => now);
    var a = p();
    await a.launch();
    expect(a.allowed, isFalse);
    a = p();
    await a.launch();
    expect(a.allowed, isTrue);
    await a.shown();
    a = p();
    await a.launch();
    expect(a.allowed, isFalse);
    now = now.add(const Duration(hours: 2));
    a.background();
    now = now.add(const Duration(seconds: 5));
    expect(a.resume(), isFalse);
    a.background();
    now = now.add(const Duration(seconds: 40));
    expect(a.resume(fromAd: true), isFalse);
    a.background();
    now = now.add(const Duration(seconds: 40));
    expect(a.resume(), isTrue);
  });

  testWidgets('ouverture : rien au premier lancement, puis une publicité ; rien si elle arrive trop tard', (t) async {
    final s = MemoryEasyAdStorage();
    Future<void> launch(EasyAdClient c, String id) async {
      await t.pumpWidget(const SizedBox());
      EasyAdFullScreen.reset();
      await t.pumpWidget(MaterialApp(key: Key(id), home: EasyAdAppOpen(zone: 'open', client: c, closeAfter: Duration.zero, minInterval: Duration.zero, child: const Text('Accueil'))));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    await launch(client(storage: s), '1');
    expect(find.text('Wave'), findsNothing);
    expect(find.text('Accueil'), findsOneWidget);
    await launch(client(storage: s), '2');
    expect(find.text('Wave'), findsOneWidget);
    await t.tap(closeButton);
    await t.pumpAndSettle();
    expect(find.text('Accueil'), findsOneWidget);
    await launch(client(storage: s, delay: const Duration(seconds: 5)), '3');
    await t.pump(const Duration(seconds: 6));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Wave'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
}
