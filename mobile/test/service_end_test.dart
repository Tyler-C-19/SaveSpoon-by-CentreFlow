import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:savespoon/core/constants/service_end.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/utils/external_links.dart';
import 'package:savespoon/core/widgets/app_button.dart';
import 'package:savespoon/core/widgets/service_ended_page.dart';
import 'package:savespoon/features/auth/presentation/widgets/terms_links.dart';
import 'package:savespoon/main.dart';

import 'helpers.dart';

const _ours = 'https://api.savespoon.com';

void main() {
  final lastMoment = ServiceEnd.date.subtract(const Duration(seconds: 1));

  test('the service ends as 9 November 2027 starts in Malaysia', () {
    expect(ServiceEnd.date, DateTime.parse('2027-11-09T00:00:00+08:00'));
    expect(ServiceEnd.reached(baseUrl: _ours, now: lastMoment), isFalse);
    expect(ServiceEnd.reached(baseUrl: _ours, now: ServiceEnd.date), isTrue);
    expect(ServiceEnd.reached(baseUrl: _ours, now: DateTime(2030)), isTrue);
  });

  test('copies with their own server never end', () {
    for (final url in [
      'http://10.0.2.2:5000',
      'http://localhost:5000',
      'http://192.168.1.20:5000',
      'https://my-server.example.com',
      'https://notsavespoon.com',
      'https://savespoon.com.example.org',
    ]) {
      expect(
        ServiceEnd.reached(baseUrl: url, now: DateTime(2030)),
        isFalse,
        reason: url,
      );
    }
  });

  testWidgets('once ended, the website links open nothing', (tester) async {
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final opened = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'launch') opened.add((call.arguments as Map)['url']);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    for (final uri in [termsUri, privacyUri]) {
      expect(await launchWebPage(uri, now: ServiceEnd.date), isFalse);
    }
    expect(opened, isEmpty);
    expect(await launchWebPage(termsUri, now: lastMoment), isTrue);
    expect(opened, ['$termsUri']);
  });

  test('once ended, nothing is sent and the sign-in is not read', () async {
    var sent = 0, tokensRead = 0, told = 0;
    final api = ApiClient(
      client: MockClient((_) async {
        sent++;
        return http.Response('{}', 200);
      }),
      baseUrl: _ours,
      tokenReader: () async {
        tokensRead++;
        return 'saved-token';
      },
      serviceEnded: () => true,
      onServiceEnded: () => told++,
    );
    final ended = throwsA(
      isA<ApiException>().having(
        (e) => e.message,
        'message',
        ServerMessages.ended,
      ),
    );

    await expectLater(api.get('/api/x'), ended);
    await expectLater(api.post('/api/x', body: {'password': 'x'}), ended);
    await expectLater(api.patch('/api/x'), ended);
    await expectLater(api.put('/api/x'), ended);
    await expectLater(api.delete('/api/x'), ended);
    await expectLater(
      api.putFile('/api/x', field: 'photo', bytes: [1], filename: 'a.jpg'),
      ended,
    );
    await api.wakeUp();

    expect(sent, 0);
    expect(tokensRead, 0);
    expect(told, 7);
  });

  testWidgets('an app left open past the end changes to the notice', (
    tester,
  ) async {
    var ended = false;
    await tester.pumpWidget(
      SaveSpoonApp(
        storage: FakeTokenStorage(),
        httpClient: MockClient((_) async => http.Response('{}', 200)),
        googleAuth: FakeGoogleAuth(),
        serviceEnded: () => ended,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ServiceEndedPage), findsNothing);

    ended = true;
    await tester.enterText(find.byType(TextField).first, 'someone@example.com');
    await tester.enterText(find.byType(TextField).last, 'password123');
    final logIn = find.widgetWithText(AppButton, 'Log In');
    await tester.ensureVisible(logIn);
    await tester.tap(logIn);
    await tester.pumpAndSettle();

    expect(find.byType(ServiceEndedPage), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('Close App closes it, and the link opens the code', (
    tester,
  ) async {
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        calls.add(call.method);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final opened = <Uri>[];
    final opener = ExternalLinks.opener;
    addTearDown(() => ExternalLinks.opener = opener);
    var works = true;
    ExternalLinks.opener = (uri) async {
      opened.add(uri);
      return works;
    };
    await tester.pumpWidget(const ServiceEndedApp());

    await tester.tap(find.text('View the Code on GitHub'));
    await tester.pumpAndSettle();
    expect(
      opened.single.toString(),
      'https://github.com/Tyler-C-19/SaveSpoon-by-CentreFlow'
      '#-if-savespoon-is-no-longer-maintained',
    );
    expect(find.byType(SnackBar), findsNothing);

    works = false;
    await tester.tap(find.text('View the Code on GitHub'));
    await tester.pumpAndSettle();
    expect(find.text("Couldn't open your browser."), findsOneWidget);

    await tester.tap(find.text('Close App'));
    expect(calls, contains('SystemNavigator.pop'));
  });

  testWidgets('every word can be reached on small screens at large text', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    tester.view.devicePixelRatio = 1;
    for (final size in const [
      Size(320, 568),
      Size(360, 780),
      Size(800, 1280),
    ]) {
      for (final scale in const [1.0, 1.5, 2.0]) {
        tester.view.physicalSize = size;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await tester.pumpWidget(ServiceEndedApp(key: UniqueKey()));
        expect(
          find.byType(Image),
          scale < 1.5 ? findsOneWidget : findsNothing,
          reason: '$size at $scale',
        );
        final link = find.text('View the Code on GitHub');
        await tester.ensureVisible(link);
        await tester.pumpAndSettle();
        final reason = '$size at $scale';
        expect(tester.takeException(), isNull, reason: reason);
        expect(link.hitTestable(), findsOneWidget, reason: reason);
        expect(
          find.text('Close App').hitTestable(),
          findsOneWidget,
          reason: reason,
        );
      }
    }
  });
}
