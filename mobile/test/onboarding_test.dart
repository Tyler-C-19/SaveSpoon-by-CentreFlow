import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/routing/app_router.dart';
import 'package:savespoon/features/auth/domain/auth_user.dart';
import 'package:savespoon/features/auth/presentation/providers/auth_provider.dart';
import 'package:savespoon/features/map/data/position_source.dart';
import 'package:savespoon/features/map/presentation/providers/user_location_provider.dart';
import 'package:savespoon/features/onboarding/data/intro_store.dart';
import 'package:savespoon/features/onboarding/presentation/intro_controller.dart';
import 'package:savespoon/features/onboarding/presentation/intro_gate.dart';
import 'package:savespoon/features/onboarding/presentation/intro_page.dart';
import 'package:savespoon/features/onboarding/presentation/nav_tour.dart';
import 'package:savespoon/features/onboarding/presentation/welcome_burst.dart';
import 'package:savespoon/features/orders/domain/pickup_links.dart';
import 'package:savespoon/features/orders/presentation/widgets/pickup_link_opener.dart';
import 'package:savespoon/features/profile/data/profile_repository.dart';

import 'helpers.dart';

Future<void> _size(WidgetTester tester, Size size, {double text = 1.0}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

class _SignedIn extends AuthProvider {
  _SignedIn(this.role);

  final String role;

  @override
  AuthUser? get user => AuthUser(
    id: 'a1',
    name: 'Test User',
    email: 'test@example.com',
    role: role,
  );
}

void main() {
  group('IntroController', () {
    test('shows the intro once per account, then the tour', () async {
      final store = MemoryIntroStore();
      final controller = IntroController(store);
      await controller.check('a1');
      expect(controller.stage('a1'), IntroStage.intro);
      await controller.finishIntro();
      expect(controller.stage('a1'), IntroStage.tour);
      expect(await store.seen('a1'), isTrue);
      controller.finishTour();
      expect(controller.stage('a1'), IntroStage.welcome);
      controller.finishWelcome();
      expect(controller.stage('a1'), IntroStage.done);

      final again = IntroController(store);
      await again.check('a1');
      expect(again.stage('a1'), IntroStage.done);
      await again.check('b2');
      expect(again.stage('b2'), IntroStage.intro);
      expect(again.stage('a1'), IntroStage.checking);
    });

    test('Take the App Tour runs the tour alone, with no welcome', () async {
      final controller = IntroController(MemoryIntroStore(['a1']));
      await controller.check('a1');
      expect(controller.stage('a1'), IntroStage.done);
      controller.replay();
      expect(controller.stage('a1'), IntroStage.tour);
      controller.finishTour();
      expect(controller.stage('a1'), IntroStage.done);
    });
  });

  group('IntroPage', () {
    testWidgets('customer: three pages with Next, Back and the dots', (
      tester,
    ) async {
      var done = 0;
      await _size(tester, const Size(411, 900));
      await tester.pumpWidget(
        MaterialApp(
          home: IntroPage(role: 'customer', onDone: ([_]) => done++),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(introSlogan), findsOneWidget);
      expect(find.bySemanticsLabel('Page 1 of 3'), findsOneWidget);
      expect(find.byKey(const ValueKey('intro-back')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('intro-next')));
      await tester.pumpAndSettle();
      expect(find.text('Permissions'), findsOneWidget);
      expect(find.bySemanticsLabel('Page 2 of 3'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('intro-back')));
      await tester.pumpAndSettle();
      expect(find.text(introSlogan), findsOneWidget);

      await tester.drag(
        find.byKey(const ValueKey('intro-pages')),
        const Offset(-400, 0),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('intro-next')));
      await tester.pumpAndSettle();
      expect(find.text('Food You Can Eat'), findsOneWidget);
      expect(find.text('Halal Only'), findsOneWidget);
      for (final allergen in ['Egg', 'Belacan']) {
        expect(find.text(allergen), findsOneWidget);
      }

      await tester.tap(find.text('Egg'));
      await tester.pumpAndSettle();
      final egg = tester.widget<FilterChip>(
        find.byKey(const ValueKey('intro-avoid-egg')),
      );
      expect(egg.selected, isTrue);
      expect(find.byKey(const ValueKey('allergen-tick')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('intro-save-prefs')));
      await tester.pumpAndSettle();
      expect(done, 1);
    });

    testWidgets('Skip ends the intro from any page', (tester) async {
      var done = 0;
      await _size(tester, const Size(411, 900));
      await tester.pumpWidget(
        MaterialApp(
          home: IntroPage(role: 'customer', onDone: ([_]) => done++),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('intro-next')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('intro-skip')));
      await tester.pumpAndSettle();
      expect(done, 1);
      await tester.tap(find.byKey(const ValueKey('intro-skip')));
      await tester.pumpAndSettle();
      expect(done, 1);
    });

    testWidgets('vendor: welcome, notifications and the stall checklist', (
      tester,
    ) async {
      var done = 0;
      await _size(tester, const Size(411, 900));
      await tester.pumpWidget(
        MaterialApp(
          home: IntroPage(role: 'vendor', onDone: ([_]) => done++),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text("Sell What's Left Today"), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('intro-next')));
      await tester.pumpAndSettle();
      expect(find.text("Don't Miss an Order"), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('intro-next')));
      await tester.pumpAndSettle();
      expect(find.text('Set Up Your Stall'), findsOneWidget);
      for (final step in ['description', 'photos', 'listing', 'card']) {
        expect(find.byKey(ValueKey('intro-step-$step')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('intro-verification')), findsOneWidget);
      expect(find.byKey(const ValueKey('intro-go-step')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('intro-later')));
      await tester.pumpAndSettle();
      expect(done, 1);
    });

    testWidgets('a checklist step opens its page and comes back to the list', (
      tester,
    ) async {
      var done = 0;
      await _size(tester, const Size(411, 900));
      final api = ApiClient(
        client: MockClient(
          (request) async => http.Response(
            jsonEncode(switch (request.url.path) {
              '/api/users/me/summary' => {'listingCount': 0},
              _ => {
                'user': {
                  '_id': 'v1',
                  'name': 'New Vendor',
                  'email': 'new@example.com',
                  'role': 'vendor',
                  'vendor': {
                    'stallName': 'New Stall',
                    'description': 'Rice and noodles',
                    'phone': '0123456789',
                    'address': 'UTM Skudai',
                    'location': {
                      'type': 'Point',
                      'coordinates': [103.6371, 1.5592],
                    },
                    'verificationStatus': 'waiting',
                  },
                },
              },
            }),
            200,
          ),
        ),
        tokenReader: () async => 'token',
      );
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) =>
                IntroPage(role: 'vendor', onDone: ([_]) => done++),
          ),
          GoRoute(
            path: AppRoutes.vendorStallPhotos,
            builder: (context, state) =>
                Scaffold(appBar: AppBar(), body: const Text('Photos page')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        Provider<ProfileRepository?>.value(
          value: ProfileRepository(api),
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      for (var page = 1; page < IntroPage.pageCount; page++) {
        await tester.tap(find.byKey(const ValueKey('intro-next')));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const ValueKey('intro-go-step')));
      await tester.pumpAndSettle();
      expect(find.text('Photos page'), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Set Up Your Stall'), findsOneWidget);
      expect(find.byKey(const ValueKey('intro-go-step')), findsOneWidget);
      expect(done, 0);
    });

    for (final status in ['verified', 'rejected']) {
      testWidgets('a stall already $status has no verification note', (
        tester,
      ) async {
        await _size(tester, const Size(411, 900));
        final api = ApiClient(
          client: MockClient(
            (request) async => http.Response(
              jsonEncode(switch (request.url.path) {
                '/api/users/me/summary' => {'listingCount': 0},
                _ => {
                  'user': {
                    '_id': 'v1',
                    'name': 'Vendor',
                    'email': 'stall@example.com',
                    'role': 'vendor',
                    'vendor': {
                      'stallName': 'Stall',
                      'description': 'Rice',
                      'phone': '0123456789',
                      'address': 'UTM Skudai',
                      'location': {
                        'type': 'Point',
                        'coordinates': [103.6371, 1.5592],
                      },
                      'verificationStatus': status,
                    },
                  },
                },
              }),
              200,
            ),
          ),
          tokenReader: () async => 'token',
        );
        await tester.pumpWidget(
          Provider<ProfileRepository?>.value(
            value: ProfileRepository(api),
            child: MaterialApp(
              home: IntroPage(role: 'vendor', onDone: ([_]) {}),
            ),
          ),
        );
        await tester.pumpAndSettle();
        for (var page = 1; page < IntroPage.pageCount; page++) {
          await tester.tap(find.byKey(const ValueKey('intro-next')));
          await tester.pumpAndSettle();
        }
        expect(find.byKey(const ValueKey('intro-step-photos')), findsOneWidget);
        expect(find.byKey(const ValueKey('intro-verification')), findsNothing);
      });
    }
  });

  group('NavTour', () {
    Widget shell(Widget tour) => MaterialApp(
      home: Stack(
        children: [
          Scaffold(
            appBar: AppBar(
              actions: [
                Builder(
                  builder: (context) =>
                      SizedBox(key: TourKeys.header, width: 100, height: 48),
                ),
              ],
            ),
            body: const SizedBox.expand(),
            bottomNavigationBar: Builder(
              builder: (context) => SizedBox(key: TourKeys.bar, height: 64),
            ),
          ),
          Positioned.fill(child: tour),
        ],
      ),
    );

    testWidgets('steps through each tab and the header, then ends', (
      tester,
    ) async {
      await _size(tester, const Size(400, 800));
      var done = 0;
      await tester.pumpWidget(
        shell(
          NavTour(steps: customerTour, tabCount: 4, onDone: ([_]) => done++),
        ),
      );
      await tester.pumpAndSettle();
      for (var i = 0; i < customerTour.length; i++) {
        expect(find.text(customerTour[i].title), findsOneWidget);
        expect(find.text('${i + 1} of ${customerTour.length}'), findsOneWidget);
        final card = tester.getRect(find.byKey(const ValueKey('tour-card')));
        switch (customerTour[i].target) {
          case TourTarget.tab:
            expect(card.bottom, lessThanOrEqualTo(800 - 64));
          case TourTarget.header:
            expect(card.top, greaterThan(48));
          case TourTarget.page:
            // Nothing singled out: the note in the middle of the screen.
            expect(card.center.dy, closeTo(400, 1));
        }
        expect(
          find.text(i == customerTour.length - 1 ? 'Done' : 'Next'),
          findsOneWidget,
        );
        if (i == 0) {
          expect(find.byKey(const ValueKey('tour-back')), findsNothing);
        } else {
          await tester.tap(find.byKey(const ValueKey('tour-back')));
          await tester.pumpAndSettle();
          expect(find.text('$i of ${customerTour.length}'), findsOneWidget);
          await tester.tap(find.byKey(const ValueKey('tour-next')));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byKey(const ValueKey('tour-next')));
        await tester.pumpAndSettle();
      }
      expect(done, 1);
    });

    testWidgets('Skip Tour ends it at once', (tester) async {
      await _size(tester, const Size(400, 800));
      var done = 0;
      await tester.pumpWidget(
        shell(NavTour(steps: vendorTour, tabCount: 3, onDone: ([_]) => done++)),
      );
      await tester.pumpAndSettle();
      expect(find.text('1 of ${vendorTour.length}'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('tour-skip')));
      await tester.pumpAndSettle();
      expect(done, 1);
    });
  });

  group('IntroGate', () {
    for (final (role, home, profile, steps) in [
      (
        'customer',
        AppRoutes.customerHome,
        AppRoutes.customerProfile,
        customerTour,
      ),
      ('vendor', AppRoutes.vendorHome, AppRoutes.vendorProfile, vendorTour),
    ]) {
      Future<(GoRouter, IntroController)> open(
        WidgetTester tester, {
        required bool seen,
      }) async {
        await _size(tester, const Size(411, 900));
        final controller = IntroController(MemoryIntroStore([if (seen) 'a1']));
        final auth = _SignedIn(role);
        final router = GoRouter(
          initialLocation: home,
          routes: [
            ShellRoute(
              builder: (context, state, child) =>
                  IntroGate(role: role, child: child),
              routes: [
                for (final route in {
                  home,
                  for (final step in steps)
                    if (step.target != TourTarget.page) ?step.route,
                })
                  GoRoute(
                    path: route,
                    builder: (context, state) => Scaffold(body: Text(route)),
                  ),
              ],
            ),
            GoRoute(
              path: profile,
              builder: (context, state) => Scaffold(
                appBar: AppBar(),
                body: TextButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                    controller.replay();
                  },
                  child: const Text('Profile page'),
                ),
              ),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider?>.value(value: auth),
              ChangeNotifierProvider<IntroController?>.value(value: controller),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();
        return (router, controller);
      }

      Future<void> replay(WidgetTester tester, GoRouter router) async {
        router.push(profile);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Profile page'));
        await tester.pumpAndSettle();
        expect(find.byType(NavTour), findsOneWidget);
      }

      Future<void> expectOnProfile(WidgetTester tester) async {
        expect(find.byType(NavTour), findsNothing);
        expect(find.text('Profile page'), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('Profile page'), findsNothing);
        expect(find.byType(IntroGate), findsOneWidget);
      }

      testWidgets('$role: a replayed tour ends on My Profile', (tester) async {
        final (router, _) = await open(tester, seen: true);
        await replay(tester, router);
        for (var i = 0; i < steps.length; i++) {
          await tester.tap(find.byKey(const ValueKey('tour-next')));
          await tester.pumpAndSettle();
        }
        await expectOnProfile(tester);
      });

      testWidgets('$role: skipping a replayed tour goes back to My Profile', (
        tester,
      ) async {
        final (router, _) = await open(tester, seen: true);
        await replay(tester, router);
        await tester.tap(find.byKey(const ValueKey('tour-next')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('tour-skip')));
        await tester.pumpAndSettle();
        await expectOnProfile(tester);
        expect(find.text(home), findsOneWidget);
      });

      testWidgets('$role: the first tour ends on Home', (tester) async {
        final (_, controller) = await open(tester, seen: false);
        await controller.finishIntro();
        await tester.pumpAndSettle();
        for (var i = 0; i < steps.length; i++) {
          await tester.tap(find.byKey(const ValueKey('tour-next')));
          await tester.pumpAndSettle();
        }
        await tester.pumpAndSettle(const Duration(seconds: 1));
        expect(find.byType(NavTour), findsNothing);
        expect(find.text('Profile page'), findsNothing);
        expect(find.text(home), findsOneWidget);
      });
    }
  });

  group('WelcomeBurst', () {
    testWidgets('greets by name and ends on its own', (tester) async {
      await _size(tester, const Size(360, 800));
      var done = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: WelcomeBurst(name: 'Din', onDone: ([_]) => done++),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Welcome to SaveSpoon'), findsOneWidget);
      expect(find.text("You're all set, Din."), findsOneWidget);
      await tester.pump(WelcomeBurst.length);
      expect(done, 1);
      // Faded out by the end, not back at full strength for a last frame.
      final fade = tester.widget<FadeTransition>(
        find
            .descendant(
              of: find.byKey(const ValueKey('welcome-burst')),
              matching: find.byType(FadeTransition),
            )
            .first,
      );
      expect(fade.opacity.value, 0);
    });

    testWidgets('a tap ends it early', (tester) async {
      await _size(tester, const Size(360, 800), text: 2.0);
      var done = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: WelcomeBurst(name: 'Customer', onDone: ([_]) => done++),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('welcome-burst')));
      expect(done, 1);
      await tester.pump(WelcomeBurst.length);
      expect(done, 1);
    });
  });

  test(
    'a failed location follow is not restarted when the app returns',
    () async {
      final source = FakePositionSource(access: LocationAccess.allowed);
      final location = UserLocationProvider(source);
      addTearDown(location.dispose);
      await location.refreshIfAllowed();
      expect(source.watchers, 1);
      source.moves.addError(Exception('settings declined'));
      await Future<void>.delayed(Duration.zero);
      await location.refreshIfAllowed();
      expect(source.watchers, 1);
      await location.askPermission();
      expect(source.watchers, 2);
    },
  );

  testWidgets('a scanned pickup QR waits for the welcome to end', (
    tester,
  ) async {
    final links = PickupLinks()..start();
    final controller = IntroController(MemoryIntroStore());
    await controller.check('a1');
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<PickupLinks>(create: (_) => links),
          ChangeNotifierProvider<IntroController>(create: (_) => controller),
          ChangeNotifierProvider<AuthProvider>(
            create: (_) => _SignedIn('customer'),
          ),
        ],
        child: const MaterialApp(
          home: PickupLinkOpener(role: 'customer', child: Scaffold()),
        ),
      ),
    );
    await tester.binding.handlePushRoute('https://savespoon.com/p/K7MQ4P');
    await controller.finishIntro();
    controller.finishTour();
    await tester.pumpAndSettle();
    expect(find.text('Show This to the Stall'), findsNothing);

    controller.finishWelcome();
    await tester.pumpAndSettle();
    expect(find.text('Show This to the Stall'), findsOneWidget);
  });
}
