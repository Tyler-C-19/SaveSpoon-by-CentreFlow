import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savespoon/features/auth/presentation/pages/login_page.dart';
import 'package:savespoon/features/home/presentation/widgets/role_shell.dart';
import 'package:savespoon/features/vendor_orders/presentation/pages/vendor_order_details_page.dart';

import 'helpers.dart';

const _link = 'https://savespoon.com/p/K7MQ4P';

Future<List<String>> _start(
  WidgetTester tester, {
  String? role,
  bool found = true,
}) async {
  final asked = <String>[];
  await startApp(
    tester,
    storage: FakeTokenStorage(token: role == null ? null : 'saved'),
    onRequest: (request) async {
      final path = request.url.path;
      if (path.startsWith('/api/orders/vendor/code/')) {
        asked.add(path.split('/').last);
        return found
            ? jsonResponse({'orderId': 'o1'})
            : jsonResponse({'error': 'No open order here.'}, 404);
      }
      if (path == '/api/orders/vendor/o1') {
        return jsonResponse({'error': 'Order not found.'}, 404);
      }
      return jsonResponse({
        'user': {...userJson, 'role': role, 'hasVendorProfile': true},
        'vendor': {'description': 'Rice'},
      });
    },
  );
  await tester.pumpAndSettle();
  return asked;
}

Future<void> _scan(WidgetTester tester, String link) async {
  await tester.binding.handlePushRoute(link);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump(const Duration(milliseconds: 600));
}

void _startedFrom(WidgetTester tester, String link) {
  tester.platformDispatcher.defaultRouteNameTestValue = link;
  addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
}

void main() {
  testWidgets('a scanned link opens the order for its stall', (tester) async {
    final asked = await _start(tester, role: 'vendor');
    await _scan(tester, _link);

    expect(asked, ['K7MQ4P']);
    final page = tester.widget<VendorOrderDetailsPage>(
      find.byType(VendorOrderDetailsPage),
    );
    expect(page.orderId, 'o1');
    expect(find.byType(RoleShell, skipOffstage: false), findsOneWidget);
  });

  testWidgets('the app started from a link opens the order after the splash', (
    tester,
  ) async {
    _startedFrom(tester, _link);
    final asked = await _start(tester, role: 'vendor');
    await tester.pump(const Duration(seconds: 1));

    expect(asked, ['K7MQ4P']);
    expect(find.byType(VendorOrderDetailsPage), findsOneWidget);
  });

  testWidgets('a code from another stall says why', (tester) async {
    await _start(tester, role: 'vendor', found: false);
    await _scan(tester, _link);

    expect(find.text("Couldn't Open the Order"), findsOneWidget);
    expect(find.text('No open order here.'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.byType(VendorOrderDetailsPage), findsNothing);
  });

  testWidgets('a customer is told to show it to the stall', (tester) async {
    final asked = await _start(tester, role: 'customer');
    await _scan(tester, _link);

    expect(find.text('Show This to the Stall'), findsOneWidget);
    expect(asked, isEmpty);
  });

  testWidgets('signed out, it asks to log in', (tester) async {
    _startedFrom(tester, _link);
    final asked = await _start(tester);

    expect(find.byType(LoginPage), findsOneWidget);
    expect(find.text('Log in to open this pickup QR.'), findsOneWidget);
    expect(asked, isEmpty);
  });

  testWidgets('a link without a pickup code changes nothing', (tester) async {
    final asked = await _start(tester, role: 'vendor');
    await _scan(tester, 'https://savespoon.com/p/');

    expect(find.byType(RoleShell), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(asked, isEmpty);
  });
}
