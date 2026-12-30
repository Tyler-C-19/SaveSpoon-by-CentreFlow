import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:savespoon/features/auth/data/splash_store.dart';
import 'package:savespoon/features/auth/presentation/pages/login_page.dart';
import 'package:savespoon/features/auth/presentation/pages/splash_page.dart';
import 'package:savespoon/features/home/presentation/pages/home_page.dart';
import 'package:savespoon/main.dart';

import 'helpers.dart';

Future<void> _open(
  WidgetTester tester,
  SplashStore store, {
  FakeTokenStorage? storage,
  Future<http.Response> Function()? me,
}) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    SaveSpoonApp(
      storage: storage ?? FakeTokenStorage(),
      httpClient: MockClient(
        (request) async => request.url.path == '/api/cart'
            ? jsonResponse({
                'cart': {'items': [], 'total': 0, 'warnings': []},
              })
            : me == null
            ? throw UnimplementedError()
            : me(),
      ),
      googleAuth: FakeGoogleAuth(),
      splashStore: store,
    ),
  );
  await tester.pump();
}

void _reduceMotion(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

void main() {
  group('first launch', () {
    testWidgets('plays the full splash with the slogan', (tester) async {
      final store = MemorySplashStore();
      await _open(tester, store);

      await tester.pump(SplashPage.displayTime * 0.42);
      expect(find.text(SplashPage.slogan), findsOneWidget);

      await tester.pump(SplashPage.displayTime * 0.4);
      expect(find.byType(SplashPage), findsOneWidget);
      expect(find.byType(LoginPage), findsNothing);

      await tester.pump(SplashPage.displayTime * 0.2);
      await tester.pumpAndSettle();
      expect(find.byType(SplashPage), findsNothing);
      expect(find.byType(LoginPage), findsOneWidget);
    });

    testWidgets('remembers that the full splash was seen', (tester) async {
      final store = MemorySplashStore();
      await _open(tester, store);

      expect(await store.seen(), isTrue);

      await tester.pump(SplashPage.displayTime);
      await tester.pumpAndSettle();
    });
  });

  group('later launches', () {
    testWidgets('play the same sequence faster, without the slogan', (
      tester,
    ) async {
      await _open(tester, MemorySplashStore(played: true));

      await tester.pump(SplashPage.shortTime * 0.42);
      expect(find.byKey(SplashPage.logoKey), findsOneWidget);
      expect(find.text(SplashPage.slogan), findsNothing);

      await tester.pump(SplashPage.shortTime * 0.4);
      expect(find.byType(SplashPage), findsOneWidget);
      expect(find.byKey(SplashPage.sheetKey), findsOneWidget);

      await tester.pump(SplashPage.shortTime * 0.2);
      await tester.pumpAndSettle();
      expect(find.byType(SplashPage), findsNothing);
      expect(find.byType(LoginPage), findsOneWidget);
    });

    testWidgets('are much shorter than the first launch', (tester) async {
      expect(
        SplashPage.shortTime.inMilliseconds,
        lessThan(SplashPage.displayTime.inMilliseconds * 0.6),
      );
      await _open(tester, MemorySplashStore(played: true));

      await tester.pump(SplashPage.shortTime);
      await tester.pumpAndSettle();
      expect(find.byType(LoginPage), findsOneWidget);
    });

    testWidgets('signed in, go home after the short splash', (tester) async {
      final slow = Completer<http.Response>();
      await _open(
        tester,
        MemorySplashStore(played: true),
        storage: FakeTokenStorage(
          token: 'saved',
          userJson: jsonEncode(userJson),
        ),
        me: () => slow.future,
      );

      await tester.pump(SplashPage.shortTime * 0.3);
      expect(find.byKey(SplashPage.logoKey), findsOneWidget);
      await tester.pump(SplashPage.shortTime * 0.3);
      await tester.pumpAndSettle();

      expect(find.byType(SplashPage), findsNothing);
      expect(find.byType(HomePage), findsOneWidget);
      slow.complete(jsonResponse({'user': userJson}));
      await tester.pumpAndSettle();
    });

    testWidgets('with reduced motion, the first launch holds the slogan for '
        '2.5 seconds', (tester) async {
      _reduceMotion(tester);
      await _open(tester, MemorySplashStore());

      expect(find.text(SplashPage.slogan), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 2400));
      expect(find.byType(LoginPage), findsNothing);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(find.byType(LoginPage), findsOneWidget);
    });

    testWidgets('with reduced motion, the logo shows briefly, then moves on', (
      tester,
    ) async {
      _reduceMotion(tester);
      await _open(tester, MemorySplashStore(played: true));

      expect(find.byKey(SplashPage.logoKey), findsOneWidget);
      expect(find.text(SplashPage.slogan), findsNothing);
      expect(find.byType(LoginPage), findsNothing);

      await tester.pump(SplashPage.stillTime);
      await tester.pumpAndSettle();
      expect(find.byType(LoginPage), findsOneWidget);
    });
  });
}
