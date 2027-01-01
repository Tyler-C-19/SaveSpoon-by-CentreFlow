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

double _sloganOpacity(WidgetTester tester) => tester
    .widget<Opacity>(
      find.ancestor(
        of: find.text(SplashPage.slogan),
        matching: find.byType(Opacity),
      ),
    )
    .opacity;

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
    testWidgets('play the same sequence faster', (tester) async {
      await _open(tester, MemorySplashStore(played: true));

      await tester.pump(SplashPage.shortTime * 0.42);
      expect(find.byKey(SplashPage.logoKey), findsOneWidget);

      await tester.pump(SplashPage.shortTime * 0.4);
      expect(find.byType(SplashPage), findsOneWidget);
      expect(find.byKey(SplashPage.sheetKey), findsOneWidget);

      await tester.pump(SplashPage.shortTime * 0.2);
      await tester.pumpAndSettle();
      expect(find.byType(SplashPage), findsNothing);
      expect(find.byType(LoginPage), findsOneWidget);
    });

    testWidgets('show the slogan for half a second or more', (tester) async {
      await _open(tester, MemorySplashStore(played: true));

      await tester.pump(SplashPage.shortTime * 0.28);
      expect(_sloganOpacity(tester), 1);
      await tester.pump(const Duration(milliseconds: 500));
      expect(_sloganOpacity(tester), 1);

      await tester.pump(SplashPage.shortTime * 0.2);
      expect(_sloganOpacity(tester), 0);
      await tester.pumpAndSettle();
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

    testWidgets('a slow first frame of Home delays the fade, not skips it', (
      tester,
    ) async {
      await _open(
        tester,
        MemorySplashStore(played: true),
        storage: FakeTokenStorage(
          token: 'saved',
          userJson: jsonEncode(userJson),
        ),
        me: () async => jsonResponse({'user': userJson}),
      );
      double homeOpacity() => tester
          .widget<FadeTransition>(
            find
                .ancestor(
                  of: find.byType(HomePage),
                  matching: find.byType(FadeTransition),
                )
                .last,
          )
          .opacity
          .value;

      await tester.pump(SplashPage.shortTime * 0.3);
      await tester.pump(SplashPage.shortTime * 0.3);
      while (find.byType(HomePage).evaluate().isEmpty) {
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 600));
      expect(homeOpacity(), lessThan(0.1));
      expect(find.byType(SplashPage), findsOneWidget);

      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(homeOpacity(), 1);
      expect(find.byType(SplashPage), findsNothing);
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

    testWidgets('with reduced motion, the logo and slogan show briefly, then '
        'move on', (tester) async {
      _reduceMotion(tester);
      await _open(tester, MemorySplashStore(played: true));

      expect(find.byKey(SplashPage.logoKey), findsOneWidget);
      expect(_sloganOpacity(tester), 1);
      expect(find.byType(LoginPage), findsNothing);

      await tester.pump(SplashPage.stillTime);
      await tester.pumpAndSettle();
      expect(find.byType(LoginPage), findsOneWidget);
    });
  });
}
