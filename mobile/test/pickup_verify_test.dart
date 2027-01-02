// Scan QR, Type Code and Mark Collected.
import 'dart:convert';
import 'dart:ui' show ImageByteFormat, PictureRecorder;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/features/orders/data/order_repository.dart';
import 'package:savespoon/features/vendor_orders/data/vendor_order_repository.dart';
import 'package:savespoon/features/vendor_orders/presentation/pages/scan_pickup_page.dart';
import 'package:savespoon/features/vendor_orders/presentation/pages/vendor_order_details_page.dart';
import 'package:savespoon/features/vendor_orders/presentation/pages/vendor_orders_page.dart';
import 'package:savespoon/features/vendor_orders/presentation/widgets/pickup_sheet.dart';

import 'helpers.dart';
import 'vendor_order_repository_test.dart' show groupJson, vendorOrderJson;

// Answers the vendor endpoints these pages call and records every request.
class _Server {
  _Server({this.group, this.codes = const {}});

  Map<String, dynamic>? group;
  // Code -> order ID; any other code gets the server's "no order" answer.
  final Map<String, String> codes;
  final List<http.Request> requests = [];

  http.Response respond(http.Request request) {
    requests.add(request);
    final path = request.url.path;
    if (path.startsWith('/api/orders/vendor/code/')) {
      final id = codes[path.split('/').last];
      return id == null
          ? jsonResponse({
              'code': 'NO_ORDER_FOR_CODE',
              'error': 'No open order with this code at your stall.',
            }, 404)
          : jsonResponse({'orderId': id, 'pickupEnded': false});
    }
    if (path.endsWith('/collect')) {
      final whole = jsonDecode(request.body)['wholeGroup'] == true;
      return jsonResponse({
        'collected': [
          vendorOrderJson(status: 'completed'),
          if (whole) vendorOrderJson(id: 'o2', status: 'completed'),
        ],
      });
    }
    if (path == '/api/orders/vendor') {
      return jsonResponse({'groups': [], 'hasMore': false});
    }
    if (path == '/api/orders/vendor/summary') {
      return jsonResponse({'toCollect': 0, 'value': 0, 'pending': 0});
    }
    if (path == '/api/listings/mine') return jsonResponse({'listings': []});
    final found = group;
    return found == null
        ? jsonResponse({'error': "We couldn't find this order."}, 404)
        : jsonResponse({'group': found, 'orderId': 'o1'});
  }

  List<http.Request> get posts => [
    for (final request in requests)
      if (request.method == 'POST') request,
  ];

  List<String> get lookups => [
    for (final request in requests)
      if (request.url.path.startsWith('/api/orders/vendor/code/'))
        request.url.path.split('/').last,
  ];
}

Future<void> _pump(
  WidgetTester tester,
  _Server server,
  Widget page, {
  double width = 411,
  double scale = 1,
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = ApiClient(
    client: MockClient((request) async => server.respond(request)),
  );
  await tester.pumpWidget(
    Provider<OrderRepository>.value(
      value: OrderRepository(api),
      child: MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: page,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

// A stand-in camera: the test "scans" by calling [scan], and [problem]
// shows what appears when the camera can't be used.
class _FakeCamera {
  ValueChanged<String>? scan;
  CameraProblem? problem;
  // The page's latest asks: try again (attempt) and camera on or off.
  int attempt = 0;
  bool active = true;
  bool frozen = false;
  bool found = false;

  Widget build(BuildContext context, PickupCamera camera) {
    scan = camera.onScan;
    // A new attempt with the camera still refused answers at once, like
    // Android when it no longer asks.
    if (camera.attempt != attempt && problem == CameraProblem.denied) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => camera.onRefused?.call(),
      );
    }
    attempt = camera.attempt;
    active = camera.active;
    frozen = camera.frozen;
    found = camera.found;
    if (!camera.active) {
      return const ColoredBox(
        key: ValueKey('fake-camera-off'),
        color: Colors.white,
      );
    }
    final shown = problem;
    return shown == null
        ? const ColoredBox(key: ValueKey('fake-camera'), color: Colors.black)
        : camera.unavailable(shown);
  }
}

// Opens the scanner from a button, as the Orders tab does, and keeps what
// it closes with.
Widget _scanHost(
  _FakeCamera camera,
  List<String?> results, {
  Future<void> Function()? openSettings,
}) => Builder(
  builder: (context) => Scaffold(
    body: Center(
      child: TextButton(
        onPressed: () async => results.add(
          await Navigator.of(context).push<String>(
            MaterialPageRoute(
              builder: (_) => ScanPickupPage(
                camera: camera.build,
                openSettings: openSettings,
              ),
            ),
          ),
        ),
        child: const Text('Open scanner'),
      ),
    ),
  ),
);

Future<void> _openScanner(WidgetTester tester) async {
  await tester.tap(find.text('Open scanner'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Scan QR sits at the right of the All Orders title', (
    tester,
  ) async {
    await _pump(
      tester,
      _Server(),
      const Scaffold(body: VendorOrdersPage()),
      width: 600,
    );

    final title = tester.getRect(find.text('All Orders'));
    final button = tester.getRect(find.byKey(const ValueKey('vendor-scan-qr')));
    expect(find.text('Scan QR'), findsOneWidget);
    expect(button.left, greaterThan(title.right));
    expect(button.center.dy, moreOrLessEquals(title.center.dy, epsilon: 6));
    expect(600 - button.right, lessThan(24));
    expect(button.height, greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);
  });

  // Scan QR stays on the title's line, as just its icon when the title needs
  // the room; the title never breaks inside a word.
  testWidgets('the Orders tab catches up while a page covers it', (
    tester,
  ) async {
    final server = _Server();
    await _pump(tester, server, const Scaffold(body: VendorOrdersPage()));
    int lists() => server.requests
        .where((request) => request.url.path == '/api/orders/vendor')
        .length;
    final before = lists();

    // In view, the tab reloads after its own actions, not on this signal.
    VendorOrderRepository.changed.value++;
    await tester.pumpAndSettle();
    expect(lists(), before);

    // Covered, such as by an order's details where the vendor confirms or
    // collects: it reloads now, so it is right on the way back.
    Navigator.of(tester.element(find.byType(VendorOrdersPage)))
        .push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await tester.pumpAndSettle();
    VendorOrderRepository.changed.value++;
    await tester.pumpAndSettle();
    expect(lists(), before + 1);
  });

  testWidgets('a scanned QR opens the pickup sheet; collecting stays here', (
    tester,
  ) async {
    final server = _Server(
      codes: {'K7MQ4P': 'o7'},
      group: groupJson([vendorOrderJson(id: 'o7', status: 'confirmed')]),
    );
    final camera = _FakeCamera();
    final results = <String?>[];
    await _pump(tester, server, _scanHost(camera, results));
    await _openScanner(tester);

    expect(find.text('Scan Pickup QR'), findsOneWidget);
    camera.scan!('https://savespoon.com/p/k7mq4p');
    await tester.pump();
    expect(camera.found, isTrue, reason: 'the frame turns green');
    await tester.pumpAndSettle();

    expect(server.lookups, ['K7MQ4P'], reason: 'the code is read, not opened');
    expect(find.byKey(const ValueKey('pickup-sheet')), findsOneWidget);
    expect(find.text('Aisyah'), findsOneWidget);
    expect(find.text('Nasi Lemak'), findsOneWidget);
    expect(find.text('× 2'), findsOneWidget);
    expect(find.text('2 items · RM\u00A09.00'), findsOneWidget);
    expect(find.text('Collect RM 9.00 before handing over.'), findsOneWidget);
    expect(find.text('Mark Collected'), findsOneWidget);
    expect(find.byKey(const ValueKey('pickup-sheet-confirms')), findsNothing);
    expect(camera.frozen, isTrue);

    await tester.tap(find.byKey(const ValueKey('pickup-sheet-collect')));
    await tester.pumpAndSettle();
    expect(server.posts.single.url.path, '/api/orders/vendor/o7/collect');
    expect(find.byKey(const ValueKey('pickup-sheet-done')), findsOneWidget);
    await tester.pump(PickupSheet.doneFor);
    await tester.pumpAndSettle();

    // Back to the live camera for the next customer.
    expect(find.byKey(const ValueKey('pickup-sheet')), findsNothing);
    expect(find.text('Scan Pickup QR'), findsOneWidget);
    expect(results, isEmpty);
    expect(camera.frozen, isFalse);
    expect(camera.found, isFalse);
    // The same QR, still in view, isn't looked up again straight away.
    camera.scan!('https://savespoon.com/p/k7mq4p');
    await tester.pumpAndSettle();
    expect(server.lookups, ['K7MQ4P']);
  });

  for (final width in [320.0, 411.0]) {
    testWidgets(
      'a 20-item checkout scrolls its items; the buttons stay on screen ($width)',
      (tester) async {
        final orders = [
          for (var i = 1; i <= 20; i++)
            vendorOrderJson(
              id: 'o$i',
              item: 'Demo Max ${i.toString().padLeft(2, '0')}',
              quantity: 1,
              total: 3,
            ),
        ];
        final server = _Server(
          codes: {'K7MQ4P': 'o1'},
          group: groupJson(orders, key: 'checkout-max'),
        );
        final camera = _FakeCamera();
        await _pump(
          tester,
          server,
          _scanHost(camera, []),
          width: width,
          scale: 1.3,
        );
        await _openScanner(tester);
        camera.scan!('K7MQ4P');
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('20 items · RM\u00A060.00'), findsOneWidget);
        expect(find.text('Mark All Collected\u00A0(20)'), findsOneWidget);
        for (final key in [
          'pickup-sheet-collect',
          'pickup-sheet-view',
          'pickup-sheet-not-yet',
        ]) {
          expect(
            find.byKey(ValueKey(key)).hitTestable(),
            findsOneWidget,
            reason: '$key on screen without scrolling',
          );
        }
        // The last item is reached by scrolling the list.
        expect(find.text('Demo Max 20').hitTestable(), findsNothing);
        await tester.scrollUntilVisible(
          find.text('Demo Max 20'),
          200,
          scrollable: find.descendant(
            of: find.byKey(const ValueKey('pickup-sheet-items')),
            matching: find.byType(Scrollable),
          ),
        );
        expect(find.text('Demo Max 20').hitTestable(), findsOneWidget);
      },
    );
  }

  testWidgets('View Order Details opens over the scanner and comes back', (
    tester,
  ) async {
    final server = _Server(
      codes: {'K7MQ4P': 'o7'},
      group: groupJson([vendorOrderJson(id: 'o7', status: 'confirmed')]),
    );
    final camera = _FakeCamera();
    final results = <String?>[];
    await _pump(tester, server, _scanHost(camera, results));
    await _openScanner(tester);
    camera.scan!('K7MQ4P');
    await tester.pumpAndSettle();

    expect(find.text('View Order Details'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pickup-sheet-view')));
    await tester.pumpAndSettle();
    expect(find.byType(VendorOrderDetailsPage), findsOneWidget);

    // Back: the pickup sheet again, where the vendor was.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pickup-sheet')), findsOneWidget);
    expect(find.text('Scan Pickup QR'), findsOneWidget);

    // Collected on the details page: back to the camera instead.
    await tester.tap(find.byKey(const ValueKey('pickup-sheet-view')));
    await tester.pumpAndSettle();
    server.group = groupJson([vendorOrderJson(id: 'o7', status: 'completed')]);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pickup-sheet')), findsNothing);
    expect(find.text('Scan Pickup QR'), findsOneWidget);
    expect(camera.frozen, isFalse);
    expect(results, isEmpty, reason: 'the scanner stays open');
  });

  testWidgets('a pending order says Mark Collected; Not Yet sends nothing', (
    tester,
  ) async {
    final server = _Server(
      codes: {'K7MQ4P': 'o7'},
      group: groupJson([vendorOrderJson(id: 'o7')]),
    );
    final camera = _FakeCamera();
    await _pump(tester, server, _scanHost(camera, []));
    await _openScanner(tester);
    camera.scan!('K7MQ4P');
    await tester.pumpAndSettle();

    expect(find.text('Mark Collected'), findsOneWidget);
    expect(find.text('This also confirms the order.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pickup-sheet-not-yet')));
    await tester.pumpAndSettle();
    expect(server.posts, isEmpty);
    expect(find.byKey(const ValueKey('pickup-sheet')), findsNothing);
    expect(camera.frozen, isFalse);
  });

  testWidgets('a scan error pops up once, and scanning waits for it', (
    tester,
  ) async {
    final server = _Server();
    final camera = _FakeCamera();
    await _pump(tester, server, _scanHost(camera, []));
    await _openScanner(tester);

    camera.scan!('https://example.com/menu');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('scan-error')), findsOneWidget);
    expect(find.text('Not a Pickup QR'), findsOneWidget);
    expect(find.text(notPickupQr), findsOneWidget);
    expect(server.lookups, isEmpty);
    await tester.tap(find.byKey(const ValueKey('scan-error-ok')));
    await tester.pumpAndSettle();

    camera.scan!('K7MQ4P');
    await tester.pumpAndSettle();
    expect(find.text("Couldn't Open the Order"), findsOneWidget);
    expect(
      find.text('No open order with this code at your stall.'),
      findsOneWidget,
    );
    expect(server.lookups, ['K7MQ4P']);

    // While the popup shows, the camera keeps reading QRs: nothing is sent
    // and no second popup comes, so it isn't checked again and again.
    camera.scan!('K7MQ4P');
    camera.scan!('AAAAAA');
    await tester.pumpAndSettle();
    expect(server.lookups, ['K7MQ4P']);
    expect(find.byKey(const ValueKey('scan-error')), findsOneWidget);
    expect(camera.frozen, isTrue, reason: 'the picture stays still');

    // Closed, the same QR still in view is ignored for a moment.
    await tester.tap(find.byKey(const ValueKey('scan-error-ok')));
    await tester.pumpAndSettle();
    expect(camera.frozen, isFalse);
    camera.scan!('K7MQ4P');
    await tester.pumpAndSettle();
    expect(server.lookups, ['K7MQ4P']);
    expect(find.byKey(const ValueKey('scan-error')), findsNothing);
    expect(find.text('Scan Pickup QR'), findsOneWidget, reason: 'still open');
  });

  testWidgets('Type Code replaces the camera, and Back or Scan returns', (
    tester,
  ) async {
    final server = _Server();
    final camera = _FakeCamera();
    await _pump(tester, server, _scanHost(camera, []));
    await _openScanner(tester);
    expect(camera.active, isTrue);

    await tester.tap(find.byKey(const ValueKey('scan-type-code')));
    await tester.pumpAndSettle();
    expect(camera.active, isFalse);
    expect(find.text('Type Pickup Code'), findsOneWidget);
    // The footer stays where it is, under the code page (no jump).
    expect(
      find.byKey(const ValueKey('scan-type-code')).hitTestable(),
      findsNothing,
    );
    // A QR the camera saw just before is not looked up while typing.
    camera.scan!('K7MQ4P');
    await tester.pumpAndSettle();
    expect(server.lookups, isEmpty);

    await tester.tap(find.byKey(const ValueKey('scan-instead')));
    await tester.pumpAndSettle();
    expect(find.text('Type Pickup Code'), findsNothing);
    expect(camera.active, isTrue);
    expect(find.byKey(const ValueKey('fake-camera')), findsOneWidget);

    // Back while typing goes back to the camera, not out of the page.
    await tester.tap(find.byKey(const ValueKey('scan-type-code')));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Type Pickup Code'), findsNothing);
    expect(find.text('Scan Pickup QR'), findsOneWidget);
    expect(camera.active, isTrue);
  });

  testWidgets(
    'Type Code takes capitals from the code alphabet and sends at 6',
    (tester) async {
      final server = _Server(
        codes: {'K7MQ4P': 'o7'},
        group: groupJson([vendorOrderJson(id: 'o7', status: 'confirmed')]),
      );
      final camera = _FakeCamera();
      final results = <String?>[];
      await _pump(tester, server, _scanHost(camera, results));
      await _openScanner(tester);

      await tester.tap(find.byKey(const ValueKey('scan-type-code')));
      await tester.pumpAndSettle();
      expect(find.text('Type Pickup Code'), findsOneWidget);

      // A wrong code says why and clears for another try.
      await tester.enterText(
        find.byKey(const ValueKey('pickup-code-input')),
        'aaaaaa',
      );
      await tester.pumpAndSettle();
      expect(server.lookups, ['AAAAAA']);
      expect(
        find.text('No open order with this code at your stall.'),
        findsOneWidget,
      );
      // Shown in place, no popup; the same field keeps the keyboard and is
      // emptied for another try.
      expect(find.byKey(const ValueKey('scan-typed-error')), findsOneWidget);
      expect(find.byKey(const ValueKey('scan-error')), findsNothing);
      final input = tester.widget<TextField>(
        find.byKey(const ValueKey('pickup-code-input')),
      );
      expect(input.focusNode!.hasFocus, isTrue);
      expect(input.controller!.text, isEmpty);

      await tester.enterText(
        find.byKey(const ValueKey('pickup-code-input')),
        'k7mq4p',
      );
      await tester.pumpAndSettle();
      expect(server.lookups.last, 'K7MQ4P');
      expect(find.byKey(const ValueKey('pickup-sheet')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('pickup-sheet-collect')));
      await tester.pump(PickupSheet.doneFor);
      await tester.pumpAndSettle();
      // Collected: back to the camera for the next customer.
      expect(results, isEmpty);
      expect(find.text('Type Pickup Code'), findsNothing);
      expect(camera.active, isTrue);
    },
  );

  testWidgets(
    'the aiming square is clear and the rest of the picture is grey',
    (tester) async {
      tester.view.physicalSize = const Size(400, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: ColoredBox(
              color: Colors.white,
              child: ScanFrame(found: false),
            ),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('scan-shade')), findsOneWidget);
      final paint = tester.widget<CustomPaint>(
        find.byKey(const ValueKey('scan-shade')),
      );
      final shade = paint.painter!;
      // The shade covers a corner of the picture but not the square's centre.
      final recorder = PictureRecorder();
      shade.paint(Canvas(recorder), const Size(400, 600));
      final image = recorder.endRecording().toImageSync(400, 600);
      final bytes = (await tester.runAsync(
        () => image.toByteData(format: ImageByteFormat.rawRgba),
      ))!;
      int alphaAt(int x, int y) => bytes.getUint8((y * 400 + x) * 4 + 3);
      expect(alphaAt(10, 10), greaterThan(100), reason: 'grey outside');
      expect(alphaAt(200, 300), 0, reason: 'clear in the square');
      // The square is 65% of the width (260 px), centred.
      expect(alphaAt(200, 300 - 125), 0);
      expect(alphaAt(200, 300 - 140), greaterThan(100));
    },
  );

  test('the code entry keeps only capitals a code can hold', () {
    const formatter = PickupCodeFormatter();
    final value = formatter.formatEditUpdate(
      TextEditingValue.empty,
      const TextEditingValue(text: 'k0o1-7mq4pXYZ'),
    );
    expect(value.text, 'K7MQ4P', reason: 'no 0, O, 1, dashes or a 7th');
    expect(value.selection, const TextSelection.collapsed(offset: 6));
  });

  testWidgets(
    'with the camera refused, Turn On, Settings, and "still off" only after',
    (tester) async {
      final camera = _FakeCamera()..problem = CameraProblem.denied;
      var settingsOpened = 0;
      await _pump(
        tester,
        _Server(),
        _scanHost(camera, [], openSettings: () async => settingsOpened++),
        width: 320,
      );
      await _openScanner(tester);

      expect(find.text(CameraProblem.denied.message), findsOneWidget);
      expect(find.text('Turn On'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('scan-camera-turn-on')));
      await tester.pumpAndSettle();
      expect(camera.attempt, 1, reason: 'the camera starts again');
      // Refused at once: Android didn't ask, so Settings opens straight away
      // and the note waits for the vendor to come back.
      expect(settingsOpened, 1);
      expect(find.text(CameraProblem.denied.message), findsOneWidget);
      expect(find.text(CameraProblem.blocked.message), findsNothing);

      void backFromSettings() {
        for (final state in const [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
      }

      // Back with the camera still off: now it says so, with Open Settings.
      backFromSettings();
      await tester.pumpAndSettle();
      expect(camera.attempt, 2);
      expect(find.text(CameraProblem.blocked.message), findsOneWidget);
      await tester.tap(find.text('Open Settings'));
      await tester.pumpAndSettle();
      expect(settingsOpened, 2);

      // Turned on in Settings: back in the app the camera starts by itself.
      camera.problem = null;
      backFromSettings();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('fake-camera')), findsOneWidget);
      expect(camera.attempt, 3);
    },
  );

  testWidgets('a code typed under the camera note pops up with Type Again', (
    tester,
  ) async {
    final camera = _FakeCamera()..problem = CameraProblem.denied;
    await _pump(tester, _Server(), _scanHost(camera, []));
    await _openScanner(tester);
    await tester.enterText(
      find.byKey(const ValueKey('pickup-code-input')),
      'AAAAAA',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('scan-error')), findsOneWidget);
    expect(find.text('Type Again'), findsOneWidget);
    expect(find.text('Scan Again'), findsNothing);

    // Type Again empties the boxes, so the next code is taken.
    await tester.tap(find.text('Type Again'));
    await tester.pumpAndSettle();
    final input = tester.widget<TextField>(
      find.byKey(const ValueKey('pickup-code-input')),
    );
    expect(input.controller!.text, isEmpty);
    expect(input.focusNode!.hasFocus, isTrue);
    await tester.enterText(
      find.byKey(const ValueKey('pickup-code-input')),
      'CCCCCC',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('scan-error')), findsOneWidget);
  });

  testWidgets('a key no code uses shows which keys those are, until the next', (
    tester,
  ) async {
    expect(unusedCodeKeys, '0, 1, 2, 5, 6, 8, B, G, I, L, O, S or Z');
    await _pump(tester, _Server(), _scanHost(_FakeCamera(), []));
    await _openScanner(tester);
    await tester.tap(find.byKey(const ValueKey('scan-type-code')));
    await tester.pumpAndSettle();
    final input = find.byKey(const ValueKey('pickup-code-input'));

    await tester.enterText(input, 'A');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pickup-code-unused-key')), findsNothing);

    await tester.enterText(input, 'A0');
    await tester.pumpAndSettle();
    expect(
      find.text(
        "Pickup codes don't use 0, 1, 2, 5, 6, 8, B, G, I, L, O, S or Z.",
      ),
      findsOneWidget,
    );
    expect(tester.widget<TextField>(input).controller!.text, 'A');

    await tester.enterText(input, 'AC');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pickup-code-unused-key')), findsNothing);
    expect(tester.widget<TextField>(input).controller!.text, 'AC');
  });

  testWidgets('with the camera off, its note has the only code entry', (
    tester,
  ) async {
    final camera = _FakeCamera()..problem = CameraProblem.denied;
    await _pump(tester, _Server(), _scanHost(camera, []));
    await _openScanner(tester);
    expect(find.text(CameraProblem.denied.message), findsOneWidget);
    expect(find.byKey(const ValueKey('pickup-code-input')), findsOneWidget);
    expect(find.byKey(const ValueKey('scan-type-code')), findsNothing);
    expect(
      find.text("Point the camera at the customer's pickup QR."),
      findsNothing,
    );

    // Turned on: the camera and its footer are back.
    camera.problem = null;
    await tester.tap(find.byKey(const ValueKey('scan-camera-turn-on')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('fake-camera')), findsOneWidget);
    expect(find.byKey(const ValueKey('scan-type-code')), findsOneWidget);
  });

  testWidgets('after Not Yet the code boxes take the next code at once', (
    tester,
  ) async {
    final server = _Server(
      codes: {'K7MQ4P': 'o7'},
      group: groupJson([vendorOrderJson(id: 'o7', status: 'confirmed')]),
    );
    await _pump(tester, server, _scanHost(_FakeCamera(), []));
    await _openScanner(tester);
    await tester.tap(find.byKey(const ValueKey('scan-type-code')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('pickup-code-input')),
      'K7MQ4P',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pickup-sheet')), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);

    await tester.tap(find.byKey(const ValueKey('pickup-sheet-not-yet')));
    await tester.pumpAndSettle();
    final input = tester.widget<TextField>(
      find.byKey(const ValueKey('pickup-code-input')),
    );
    expect(input.controller!.text, isEmpty);
    expect(input.focusNode!.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue, reason: 'keyboard back');

    await tester.enterText(
      find.byKey(const ValueKey('pickup-code-input')),
      'AAAAAA',
    );
    await tester.pumpAndSettle();
    expect(server.lookups, ['K7MQ4P', 'AAAAAA']);
  });

  testWidgets('coming back to the app shows the keyboard for the code again', (
    tester,
  ) async {
    await _pump(tester, _Server(), _scanHost(_FakeCamera(), []));
    await _openScanner(tester);
    await tester.tap(find.byKey(const ValueKey('scan-type-code')));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);

    // Android hides the keyboard while the app is away.
    tester.testTextInput.hide();
    for (final state in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump(PickupCodeField.showAfterResume);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('leaving and coming back does not restart a refused camera', (
    tester,
  ) async {
    // Asking Android for the camera briefly leaves the app even when it
    // answers "no" at once; retrying on every return made the note flash.
    final camera = _FakeCamera()..problem = CameraProblem.denied;
    await _pump(tester, _Server(), _scanHost(camera, []));
    await _openScanner(tester);
    for (var i = 0; i < 3; i++) {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    }
    expect(camera.attempt, 0);
    expect(find.text(CameraProblem.denied.message), findsOneWidget);
  });

  testWidgets('typing codes does not ask Android for a refused camera again', (
    tester,
  ) async {
    const channel = MethodChannel(
      'dev.steenbakker.mobile_scanner/scanner/method',
    );
    var asked = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'state') return 2;
      if (call.method == 'request') {
        asked++;
        return false;
      }
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    final server = _Server(
      codes: {'K7MQ4P': 'o7'},
      group: groupJson([vendorOrderJson(id: 'o7', status: 'confirmed')]),
    );
    // The viewfinder never settles while it moves, so frames are counted.
    Future<void> settle() async {
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await _pump(tester, server, const SizedBox());
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(MaterialPageRoute<void>(builder: (_) => const ScanPickupPage()));
    await settle();
    expect(asked, 1);

    final input = find.byKey(const ValueKey('pickup-code-input'));
    await tester.enterText(input, 'AAAAAA');
    await settle();
    await tester.tap(find.text('Type Again'));
    await settle();
    await tester.enterText(input, 'K7MQ4P');
    await settle();
    await tester.tap(find.byKey(const ValueKey('pickup-sheet-not-yet')));
    await settle();
    expect(input, findsOneWidget);
    expect(asked, 1);

    await tester.tap(find.text('Turn On'));
    await settle();
    expect(asked, 2);
  });

  testWidgets('no camera: no Allow Camera, just the code entry', (
    tester,
  ) async {
    final camera = _FakeCamera()..problem = CameraProblem.unavailable;
    await _pump(
      tester,
      _Server(),
      _scanHost(camera, []),
      width: 320,
      scale: 1.3,
    );
    await _openScanner(tester);

    expect(find.text(CameraProblem.unavailable.message), findsOneWidget);
    expect(find.byKey(const ValueKey('scan-camera-turn-on')), findsNothing);
    expect(find.byKey(const ValueKey('pickup-code-box-5')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with the server down, scanning and Mark Collected say so', (
    tester,
  ) async {
    final camera = _FakeCamera();
    final api = ApiClient(
      client: MockClient((request) async => throw http.ClientException('down')),
    );
    tester.view.physicalSize = const Size(411, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Provider<OrderRepository>.value(
        value: OrderRepository(api),
        child: MaterialApp(theme: AppTheme.light, home: _scanHost(camera, [])),
      ),
    );
    await _openScanner(tester);
    camera.scan!('K7MQ4P');
    await tester.pumpAndSettle();
    expect(find.text(ServerMessages.unreachable), findsOneWidget);
    expect(find.text('Scan Pickup QR'), findsOneWidget, reason: 'stays open');
  });

  testWidgets('Mark Collected on Pay at Pickup says what to take, then sends', (
    tester,
  ) async {
    final server = _Server(group: groupJson([vendorOrderJson()]));
    await _pump(tester, server, const VendorOrderDetailsPage(orderId: 'o1'));

    await tester.tap(find.byKey(const ValueKey('vendor-details-collect')));
    await tester.pumpAndSettle();
    expect(find.text('Mark as Collected?'), findsOneWidget);
    expect(find.text('2 x Nasi Lemak'), findsOneWidget);
    expect(find.text('Collect RM 9.00 before handing over.'), findsOneWidget);
    expect(find.byKey(const ValueKey('collect-ended')), findsNothing);

    await tester.tap(find.text('Not Yet'));
    await tester.pumpAndSettle();
    expect(server.posts, isEmpty);

    await tester.tap(find.byKey(const ValueKey('vendor-details-collect')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('collect-dialog-confirm')));
    await tester.pumpAndSettle();
    expect(server.posts.single.url.path, '/api/orders/vendor/o1/collect');
    expect(jsonDecode(server.posts.single.body), {'wholeGroup': false});
    expect(find.text('Order collected.'), findsOneWidget);
  });

  testWidgets('a card order shows Paid · Card, with nothing to collect', (
    tester,
  ) async {
    final server = _Server(
      group: groupJson([
        vendorOrderJson(
          status: 'confirmed',
          extra: {'paymentMethod': 'card', 'paymentStatus': 'paid'},
        ),
      ]),
    );
    await _pump(tester, server, const VendorOrderDetailsPage(orderId: 'o1'));

    await tester.tap(find.byKey(const ValueKey('vendor-details-collect')));
    await tester.pumpAndSettle();
    expect(find.text('Paid · Card. Nothing to collect.'), findsOneWidget);
  });

  testWidgets('after pickup ends, Mark Collected stays with a warning', (
    tester,
  ) async {
    final server = _Server(
      group: groupJson([
        vendorOrderJson(
          status: 'confirmed',
          pickupEnd: DateTime.now().subtract(const Duration(minutes: 20)),
        ),
      ]),
    );
    await _pump(tester, server, const VendorOrderDetailsPage(orderId: 'o1'));

    expect(find.byKey(const ValueKey('vendor-details-ended')), findsOneWidget);
    expect(
      find.textContaining('You can still mark it collected.'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('vendor-details-collect')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Mark as collected anyway?'), findsOneWidget);
  });

  testWidgets(
    'a checkout has Mark All Collected and Collect on confirmed items',
    (tester) async {
      final server = _Server(
        group: groupJson([
          vendorOrderJson(id: 'o1'),
          vendorOrderJson(
            id: 'o2',
            item: 'Teh Tarik',
            status: 'confirmed',
            quantity: 1,
            total: 1.5,
          ),
          vendorOrderJson(
            id: 'o3',
            item: 'Kuih',
            status: 'cancelled',
            quantity: 1,
            total: 1,
          ),
        ], key: 'checkout-1'),
      );
      await _pump(tester, server, const VendorOrderDetailsPage(orderId: 'o1'));

      await tester.scrollUntilVisible(
        find.text('Mark All Collected\u00A0(2)'),
        200,
      );
      expect(find.text('Mark All Collected\u00A0(2)'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('vendor-item-collect-o2')),
        -200,
      );
      expect(
        find.byKey(const ValueKey('vendor-item-confirm-o1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('vendor-item-collect-o2')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('vendor-item-collect-o3')),
        findsNothing,
      );

      // Clear of the button bar that the list scrolls under.
      await Scrollable.ensureVisible(
        tester.element(find.byKey(const ValueKey('vendor-item-collect-o2'))),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('vendor-item-collect-o2')));
      await tester.pumpAndSettle();
      expect(find.text('1 x Teh Tarik'), findsOneWidget);
      expect(find.text('Collect RM 1.50 before handing over.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('collect-dialog-confirm')));
      await tester.pumpAndSettle();
      expect(server.posts.last.url.path, '/api/orders/vendor/o2/collect');
      // The "Order collected." message would cover the bottom button.
      ScaffoldMessenger.of(tester.element(find.byType(VendorOrderDetailsPage)))
          .hideCurrentSnackBar();
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Mark All Collected\u00A0(2)'),
        200,
      );
      await tester.ensureVisible(find.text('Mark All Collected\u00A0(2)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mark All Collected\u00A0(2)'));
      await tester.pumpAndSettle();
      expect(
        find.text('Collect RM 10.50 before handing over.'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('collect-dialog-confirm')));
      await tester.pumpAndSettle();
      expect(jsonDecode(server.posts.last.body), {'wholeGroup': true});
      expect(find.text('2 orders collected.'), findsOneWidget);
    },
  );

  testWidgets('a collected order shows Collected and no Mark Collected', (
    tester,
  ) async {
    final server = _Server(
      group: groupJson([vendorOrderJson(status: 'completed')]),
    );
    await _pump(tester, server, const VendorOrderDetailsPage(orderId: 'o1'));
    expect(find.text('Collected'), findsOneWidget);
    expect(find.byKey(const ValueKey('vendor-details-collect')), findsNothing);
  });

  for (final width in [320.0, 360.0, 411.0]) {
    testWidgets(
      'Mark Collected, its dialog and the scanner fit at $width px with large text',
      (tester) async {
        final server = _Server(
          group: groupJson([
            vendorOrderJson(
              status: 'confirmed',
              pickupEnd: DateTime.now().subtract(const Duration(minutes: 20)),
            ),
          ]),
        );
        await _pump(
          tester,
          server,
          const VendorOrderDetailsPage(orderId: 'o1'),
          width: width,
          scale: 1.3,
        );
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('vendor-details-collect')),
          200,
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('vendor-details-collect')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('vendor-details-collect')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Not Yet'));
        await tester.pumpAndSettle();

        await _pump(
          tester,
          _Server(),
          _scanHost(_FakeCamera(), []),
          width: width,
          scale: 1.3,
        );
        await _openScanner(tester);
        await tester.tap(find.byKey(const ValueKey('scan-type-code')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        // Hide the keyboard focus so the test ends cleanly.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      },
    );
  }
}
