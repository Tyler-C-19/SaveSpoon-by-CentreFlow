import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/routing/app_router.dart';
import 'package:savespoon/features/auth/presentation/pages/login_page.dart';
import 'package:savespoon/features/auth/presentation/pages/splash_page.dart';
import 'package:savespoon/features/home/presentation/pages/home_page.dart';
import 'package:savespoon/features/home/presentation/widgets/role_shell.dart';
import 'package:savespoon/features/notifications/data/notification_repository.dart';
import 'package:savespoon/features/notifications/data/push_platform.dart';
import 'package:savespoon/features/notifications/presentation/providers/notifications_controller.dart';
import 'package:savespoon/features/orders/data/order_repository.dart';
import 'package:savespoon/main.dart';

import 'helpers.dart';

Map<String, dynamic> userWithRole(String role) => {
  ...userJson,
  'role': role,
  'hasVendorProfile': true,
};

Future<void> startAs(
  WidgetTester tester,
  String role, {
  FakeTokenStorage? storage,
}) => startApp(
  tester,
  storage: storage ?? FakeTokenStorage(token: 'saved'),
  onRequest: (_) async => jsonResponse({
    'user': userWithRole(role),
    'vendor': {'description': 'Rice'},
  }),
);

// A phone that keeps reporting the notification it was started from, as
// Android can, and whose taps the test sends.
class _LaunchedPush extends NoPush {
  _LaunchedPush(this.launch);

  final PushMessage? launch;
  final taps = StreamController<PushMessage>.broadcast();

  @override
  Stream<PushMessage> get opened => taps.stream;

  @override
  Future<PushMessage?> launchMessage() async => launch;
}

NotificationsController _controller(PushPlatform platform) {
  final api = ApiClient(
    client: MockClient((_) async => jsonResponse({'count': 0})),
  );
  return NotificationsController(
    platform: platform,
    repository: NotificationRepository(api),
    orders: OrderRepository(api),
  );
}

const _newOrder = PushMessage(data: {'type': 'new_order', 'orderId': 'o1'});

void main() {
  group('notification links follow the account', () {
    test('the notification that started the app opens once, not again '
        'after signing in as someone else', () async {
      final platform = _LaunchedPush(_newOrder);
      addTearDown(platform.taps.close);
      final controller = _controller(platform);
      addTearDown(controller.dispose);

      await controller.signedIn('vendor');
      expect(controller.takePendingLink()?.orderId, 'o1');

      await controller.beforeSignOut();
      await controller.signedIn('customer');
      expect(controller.pendingLink, isNull);
      expect(controller.takePendingLink(), isNull);

      await controller.beforeSignOut();
      await controller.signedIn('vendor');
      expect(controller.takePendingLink(), isNull);
    });

    test("a stall's notification never opens for a customer", () async {
      final platform = _LaunchedPush(_newOrder);
      addTearDown(platform.taps.close);
      final controller = _controller(platform);
      addTearDown(controller.dispose);

      await controller.signedIn('customer');
      expect(controller.takePendingLink(), isNull);

      platform.taps.add(_newOrder);
      await pumpEventQueue();
      expect(controller.takePendingLink(), isNull);

      platform.taps.add(
        const PushMessage(data: {'type': 'vendor_cancelled', 'orderId': 'o2'}),
      );
      await pumpEventQueue();
      expect(controller.takePendingLink()?.orderId, 'o2');
    });

    test(
      'a link waiting at sign-out, or tapped while signed out, is dropped',
      () async {
        final platform = _LaunchedPush(null);
        addTearDown(platform.taps.close);
        final controller = _controller(platform);
        addTearDown(controller.dispose);

        await controller.signedIn('vendor');
        platform.taps.add(_newOrder);
        await pumpEventQueue();
        expect(controller.pendingLink, isNotNull);
        await controller.beforeSignOut();
        expect(controller.pendingLink, isNull);

        platform.taps.add(_newOrder);
        await pumpEventQueue();
        await controller.signedIn('vendor');
        expect(controller.takePendingLink(), isNull);
      },
    );
  });

  group('resolveRedirect', () {
    String? redirect(String location, {bool signedIn = true, String? role}) =>
        resolveRedirect(location: location, signedIn: signedIn, role: role);

    test('leaves the splash alone', () {
      expect(redirect(AppRoutes.splash, role: 'vendor'), isNull);
    });

    test('keeps each role inside its own routes', () {
      expect(redirect(AppRoutes.customerOrders, role: 'customer'), isNull);
      expect(redirect(AppRoutes.vendorListings, role: 'vendor'), isNull);
    });

    test('sends each role away from the other role', () {
      expect(
        redirect(AppRoutes.vendorListings, role: 'customer'),
        AppRoutes.customerHome,
      );
      expect(
        redirect(AppRoutes.customerSearch, role: 'vendor'),
        AppRoutes.vendorHome,
      );
    });

    test('sends signed-in users away from login', () {
      expect(redirect(AppRoutes.login, role: 'vendor'), AppRoutes.vendorHome);
    });

    test('sends signed-out users to login', () {
      expect(redirect(AppRoutes.vendorHome, signedIn: false), AppRoutes.login);
      expect(
        redirect(AppRoutes.customerHome, signedIn: false),
        AppRoutes.login,
      );
      expect(redirect(AppRoutes.register, signedIn: false), isNull);
    });
  });

  group('reopening the app', () {
    Future<void> open(
      WidgetTester tester,
      FakeTokenStorage storage,
      Future<http.Response> Function() me,
    ) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        SaveSpoonApp(
          storage: storage,
          httpClient: MockClient(
            (request) async => request.url.path == '/api/cart'
                ? jsonResponse({
                    'cart': {'items': [], 'total': 0, 'warnings': []},
                  })
                : me(),
          ),
          googleAuth: FakeGoogleAuth(),
        ),
      );
      await tester.pump();
    }

    Future<void> playSplash(WidgetTester tester) async {
      for (var i = 0; i < 80; i++) {
        await tester.pump(SplashPage.displayTime * 0.0125);
        if (find.byKey(SplashPage.sheetKey).evaluate().isEmpty) continue;
        final top = tester.getTopLeft(find.byKey(SplashPage.sheetKey)).dy;
        expect(top, greaterThanOrEqualTo(3000 - 1), reason: 'login panel rose');
      }
    }

    testWidgets('with a cached user, goes home without the login panel', (
      tester,
    ) async {
      final slow = Completer<http.Response>();
      await open(
        tester,
        FakeTokenStorage(token: 'saved', userJson: jsonEncode(userJson)),
        () => slow.future,
      );

      expect(find.byKey(SplashPage.sheetKey), findsNothing);
      await tester.pump(SplashPage.displayTime * 0.5);
      expect(find.byKey(SplashPage.logoKey), findsOneWidget);
      await tester.pump(SplashPage.displayTime * 0.1);
      await tester.pumpAndSettle();

      expect(find.byType(HomePage), findsOneWidget);
      expect(find.byType(SplashPage), findsNothing);
      slow.complete(jsonResponse({'user': userJson}));
      await tester.pumpAndSettle();
    });

    testWidgets('while the server is slow, holds on the logo', (tester) async {
      final slow = Completer<http.Response>();
      await open(tester, FakeTokenStorage(token: 'saved'), () => slow.future);

      await playSplash(tester);
      expect(find.byKey(SplashPage.logoKey), findsOneWidget);
      expect(find.byType(HomePage), findsNothing);

      slow.complete(jsonResponse({'user': userJson}));
      await tester.pumpAndSettle();
      expect(find.byType(HomePage), findsOneWidget);
    });

    testWidgets('an expired token still rises into login', (tester) async {
      final slow = Completer<http.Response>();
      final storage = FakeTokenStorage(token: 'expired');
      await open(tester, storage, () => slow.future);

      await playSplash(tester);
      slow.complete(jsonResponse({'error': 'Expired'}, 401));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(SplashPage.displayTime * 0.2);
      expect(
        tester.getTopLeft(find.byKey(SplashPage.sheetKey)).dy,
        lessThan(3000),
      );

      await tester.pumpAndSettle();
      expect(find.byType(LoginPage), findsOneWidget);
      expect(storage.token, isNull);
    });

    testWidgets('a saved session reaches home with animations off', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await open(
        tester,
        FakeTokenStorage(token: 'saved'),
        () async => jsonResponse({'user': userJson}),
      );

      expect(find.text('Welcome Back'), findsNothing);
      await tester.pump(SplashPage.displayTime);
      await tester.pumpAndSettle();
      expect(find.byType(HomePage), findsOneWidget);
    });

    testWidgets('logging out during the server check stays logged out', (
      tester,
    ) async {
      final slow = Completer<http.Response>();
      final storage = FakeTokenStorage(
        token: 'saved',
        userJson: jsonEncode(userJson),
      );
      await open(tester, storage, () => slow.future);
      await tester.pump(SplashPage.displayTime);
      await tester.pumpAndSettle();

      await tester.tap(find.byType(ProfileChip));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log Out'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('confirm-log-out')));
      await tester.pumpAndSettle();
      expect(find.byType(LoginPage), findsOneWidget);

      slow.complete(jsonResponse({'user': userJson}));
      await tester.pumpAndSettle();
      expect(find.byType(LoginPage), findsOneWidget);
    });
  });

  testWidgets('logging out shows the login form rising', (tester) async {
    await startAs(tester, 'customer');
    await tester.tap(find.byType(ProfileChip));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log Out'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-log-out')));

    for (var i = 0; i < 10 && find.byType(LoginPage).evaluate().isEmpty; i++) {
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 100));
    final rising = tester.getTopLeft(find.byType(LoginSheet)).dy;

    await tester.pumpAndSettle();
    final settled = tester.getTopLeft(find.byType(LoginSheet)).dy;
    expect(rising, greaterThan(settled));
  });

  testWidgets('logged out, the splash plays and the form floats up', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      SaveSpoonApp(
        storage: FakeTokenStorage(),
        httpClient: MockClient((_) async => jsonResponse({})),
        googleAuth: FakeGoogleAuth(),
      ),
    );
    await tester.pump();

    double sheetTop() => tester.getTopLeft(find.byKey(SplashPage.sheetKey)).dy;

    final tops = <double>[];
    for (var i = 0; i < 19; i++) {
      await tester.pump(SplashPage.displayTime * 0.05);
      expect(find.byKey(SplashPage.logoKey), findsOneWidget);
      tops.add(sheetTop());
    }

    expect(tops[9], 3000, reason: 'still below the screen at the halfway mark');
    expect(tops[14], lessThan(3000), reason: 'rising by three quarters');
    expect(tops[14], greaterThan(tops[18]), reason: 'keeps rising');

    await tester.pumpAndSettle();
    expect(find.byType(LoginPage), findsOneWidget);
  });

  testWidgets('the login form is already in place after the splash', (
    tester,
  ) async {
    await startApp(
      tester,
      storage: FakeTokenStorage(),
      onRequest: (_) async => jsonResponse({}),
    );
    final page = tester.widget<LoginPage>(find.byType(LoginPage));
    expect(page.sheetRises, isFalse);
  });

  testWidgets('a customer sees the customer tabs', (tester) async {
    await startAs(tester, 'customer');

    expect(find.byType(HomePage), findsOneWidget);
    expect(find.text('Search'), findsOneWidget);
    expect(find.text('Cart'), findsOneWidget);
    expect(find.text('Listings'), findsNothing);
  });

  testWidgets('the customer Search tab opens the search page', (tester) async {
    await startAs(tester, 'customer');

    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();

    expect(find.text('Search for Surplus Food'), findsOneWidget);
    expect(find.text('Coming soon'), findsNothing);
  });

  testWidgets('a vendor sees the vendor tabs', (tester) async {
    await startAs(tester, 'vendor');

    expect(find.byType(HomePage), findsOneWidget);
    expect(find.text('Listings'), findsOneWidget);
    expect(find.text('Search'), findsNothing);
    expect(find.text('Cart'), findsNothing);
  });

  testWidgets('the bottom bar floats clear of the screen edges', (
    tester,
  ) async {
    await startAs(tester, 'customer');

    final bar = tester.getRect(find.byType(NavigationBar));
    final screen = tester.getRect(find.byType(Scaffold).first);

    expect(bar.left, greaterThan(screen.left));
    expect(bar.right, lessThan(screen.right));
    expect(bar.bottom, lessThan(screen.bottom));
  });

  testWidgets('every tab shows the SaveSpoon header', (tester) async {
    await startAs(tester, 'vendor');

    for (final tab in ['Home', 'Orders']) {
      await tester.tap(find.text(tab).last);
      await tester.pumpAndSettle();
      expect(find.text('SaveSpoon'), findsOneWidget, reason: tab);
    }
    // My Profile opens on top with its own title and a way back.
    await tester.tap(find.byType(ProfileChip));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'My Profile'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('SaveSpoon'), findsOneWidget, reason: 'back from Profile');
  });

  // The vendor Orders tab is the real All Orders page, not a placeholder.
  testWidgets('the vendor Orders tab opens All Orders', (tester) async {
    await startAs(tester, 'vendor');

    await tester.tap(find.text('Orders'));
    await tester.pumpAndSettle();

    expect(find.text('All Orders'), findsOneWidget);
    expect(find.text('Coming soon'), findsNothing);
  });

  // Picking an item from All Items must not show Flutter's red "deactivated
  // widget's ancestor" screen. Uses the real router, which replaces the
  // Orders page while the list closes.
  testWidgets('picking an item in the vendor Orders tab shows no error', (
    tester,
  ) async {
    final asked = <Uri>[];
    await startApp(
      tester,
      storage: FakeTokenStorage(token: 'saved'),
      onRequest: (request) async {
        asked.add(request.url);
        switch (request.url.path) {
          case '/api/orders/vendor':
            return jsonResponse({'groups': [], 'hasMore': false});
          case '/api/orders/vendor/summary':
            return jsonResponse({'toCollect': 0, 'value': 0, 'pending': 0});
          case '/api/listings/mine':
            return jsonResponse({
              'listings': [
                {'_id': 'l1', 'title': 'Nasi Campur Set'},
              ],
            });
        }
        return jsonResponse({
          'user': userWithRole('vendor'),
          'vendor': {'description': 'Rice'},
        });
      },
    );

    await tester.tap(find.text('Orders'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('vendor-order-items')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nasi Campur Set'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('vendor-order-filter')), findsOneWidget);
    expect(asked.any((url) => url.queryParameters['listing'] == 'l1'), isTrue);

    // Removing the chip goes back to every item, also without an error.
    await tester.tap(find.byTooltip('Show All Items'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('vendor-order-items')), findsOneWidget);
  });

  testWidgets('a vendor opening a customer route returns to vendor home', (
    tester,
  ) async {
    await startAs(tester, 'vendor');

    GoRouter.of(tester.element(find.byType(HomePage)))
        .go(AppRoutes.customerOrders);
    await tester.pumpAndSettle();

    expect(find.text('Listings'), findsOneWidget);
    expect(find.text('Search'), findsNothing);
  });

  testWidgets('a saved admin session logs out', (tester) async {
    final storage = FakeTokenStorage(token: 'saved');
    await startAs(tester, 'admin', storage: storage);

    expect(find.byType(LoginPage), findsOneWidget);
    expect(find.byType(HomePage), findsNothing);
    expect(storage.token, isNull);
  });

  testWidgets('a cached admin session logs out when offline', (tester) async {
    final storage = FakeTokenStorage(
      token: 'saved',
      userJson: jsonEncode(userWithRole('admin')),
    );
    await startApp(
      tester,
      storage: storage,
      onRequest: (_) async => throw http.ClientException('offline'),
    );

    expect(find.byType(LoginPage), findsOneWidget);
    expect(storage.token, isNull);
  });

  testWidgets('admin login shows the message from the server', (tester) async {
    const message =
        "Admin accounts can't use the mobile app. Use the admin dashboard.";
    final storage = FakeTokenStorage();
    await startApp(
      tester,
      storage: storage,
      onRequest: (_) async =>
          jsonResponse({'error': message, 'code': 'ADMIN_USE_DASHBOARD'}, 403),
    );

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'boss@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'Secret123',
    );
    await tester.tap(
      find.ancestor(
        of: find.text('Log In'),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(message), findsOneWidget);
    expect(find.byType(LoginPage), findsOneWidget);
    expect(storage.token, isNull);
  });
}
