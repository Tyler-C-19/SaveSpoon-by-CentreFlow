import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:savespoon/core/constants/api_config.dart';
import 'package:savespoon/core/network/api_client.dart';

ApiClient clientReturning(MockClientHandler handler) => ApiClient(
  client: MockClient(handler),
  baseUrl: 'http://test.local',
  timeout: const Duration(seconds: 5),
);

ApiClient slowClient(MockClientHandler handler) => ApiClient(
  client: MockClient(handler),
  baseUrl: 'http://test.local',
  timeout: const Duration(seconds: 5),
  slowAfter: const Duration(milliseconds: 20),
  longWaitAfter: const Duration(milliseconds: 80),
  tokenReader: () async => 'saved-token',
);

void main() {
  test('get returns decoded JSON and uses the base URL', () async {
    late Uri requested;
    final api = clientReturning((request) async {
      requested = request.url;
      return http.Response(jsonEncode({'status': 'ok'}), 200);
    });

    expect(await api.get('/api/health'), {'status': 'ok'});
    expect(requested.toString(), 'http://test.local/api/health');
  });

  test('post sends a JSON body', () async {
    late http.Request sent;
    final api = clientReturning((request) async {
      sent = request;
      return http.Response('{}', 201);
    });

    await api.post('/api/x', body: {'a': 1});

    expect(sent.method, 'POST');
    expect(sent.headers['Content-Type'], startsWith('application/json'));
    expect(jsonDecode(sent.body), {'a': 1});
  });

  test('an error response uses the server message and status', () async {
    final api = clientReturning(
      (_) async => http.Response(jsonEncode({'error': 'Email in use'}), 409),
    );

    await expectLater(
      api.get('/api/x'),
      throwsA(
        isA<ApiException>()
            .having((e) => e.message, 'message', 'Email in use')
            .having((e) => e.statusCode, 'statusCode', 409),
      ),
    );
  });

  test('a non-JSON error falls back to a generic message', () async {
    final api = clientReturning((_) async => http.Response('<html>', 500));

    await expectLater(
      api.get('/api/x'),
      throwsA(
        isA<ApiException>()
            .having((e) => e.message, 'message', 'Something went wrong.')
            .having((e) => e.statusCode, 'statusCode', 500),
      ),
    );
  });

  test('a connection failure gives a friendly error', () async {
    final api = clientReturning((_) async => throw http.ClientException('x'));

    await expectLater(
      api.get('/api/x'),
      throwsA(
        isA<ApiException>()
            .having(
              (e) => e.message,
              'message',
              "You're offline or the server can't be reached.",
            )
            .having((e) => e.statusCode, 'statusCode', isNull),
      ),
    );
  });

  test('a refused secure connection counts as unreachable', () async {
    for (final error in const [
      HandshakeException('CERTIFICATE_VERIFY_FAILED'),
      TlsException('Bad record'),
    ]) {
      final api = clientReturning((_) async => throw error);

      await expectLater(
        api.get('/api/x'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.message, 'message', ServerMessages.unreachable)
              .having((e) => e.statusCode, 'statusCode', isNull),
        ),
      );
    }
  });

  testWidgets('a slow server gives a timeout error', (tester) async {
    final api = clientReturning((_) => Completer<http.Response>().future);

    final failed = expectLater(
      api.get('/api/x'),
      throwsA(
        isA<ApiException>().having(
          (e) => e.message,
          'message',
          'The server took too long to respond.',
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 5));
    await failed;
  });

  test('waits up to 75 seconds; waking after 6, slow after 15', () {
    expect(ApiConfig.requestTimeout, const Duration(seconds: 75));
    expect(ApiConfig.slowAfter, const Duration(seconds: 6));
    expect(ApiConfig.longWaitAfter, const Duration(seconds: 15));
    final api = ApiClient(
      client: MockClient((_) async => http.Response('{}', 200)),
    );
    expect(api.timeout, ApiConfig.requestTimeout);
    expect(api.slowAfter, ApiConfig.slowAfter);
    expect(api.longWaitAfter, ApiConfig.longWaitAfter);
  });

  testWidgets('waking turns on for a slow request and off when it answers', (
    tester,
  ) async {
    final answer = Completer<http.Response>();
    final api = slowClient((_) => answer.future);

    final pending = api.get('/api/x');
    expect(api.serverWait.value, ServerWait.none);
    await tester.pump(const Duration(milliseconds: 40));
    expect(api.serverWait.value, ServerWait.waking);

    answer.complete(http.Response('{}', 200));
    await pending;
    expect(api.serverWait.value, ServerWait.none);
  });

  testWidgets('waking stays on until every slow request has finished', (
    tester,
  ) async {
    final first = Completer<http.Response>();
    final second = Completer<http.Response>();
    final answers = [first, second];
    final api = slowClient((_) => answers.removeAt(0).future);

    final one = api.get('/api/a');
    final two = api.get('/api/b');
    await tester.pump(const Duration(milliseconds: 40));
    expect(api.serverWait.value, ServerWait.waking);

    first.complete(http.Response('{}', 200));
    await one;
    expect(api.serverWait.value, ServerWait.waking);

    second.complete(http.Response(jsonEncode({'error': 'Nope'}), 400));
    await expectLater(two, throwsA(isA<ApiException>()));
    expect(api.serverWait.value, ServerWait.none);
  });

  testWidgets('a quick answer never shows a wait', (tester) async {
    final api = slowClient((_) async => http.Response('{}', 200));
    var changes = 0;
    api.serverWait.addListener(() => changes++);

    await api.get('/api/x');
    await tester.pump(const Duration(milliseconds: 100));

    expect(api.serverWait.value, ServerWait.none);
    expect(changes, 0);
  });

  testWidgets('the wait clears when a slow request fails', (tester) async {
    final api = slowClient((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 40));
      throw http.ClientException('x');
    });

    final failed = expectLater(api.get('/api/x'), throwsA(isA<ApiException>()));
    await tester.pump(const Duration(milliseconds: 40));
    await failed;
    expect(api.serverWait.value, ServerWait.none);
  });

  group('waking or slow', () {
    late List<Completer<http.Response>> answers;
    late ApiClient api;

    setUp(() {
      answers = [];
      api = ApiClient(
        client: MockClient((_) {
          final answer = Completer<http.Response>();
          answers.add(answer);
          return answer.future;
        }),
        baseUrl: 'http://test.local',
        timeout: const Duration(seconds: 5),
        slowAfter: const Duration(milliseconds: 20),
        longWaitAfter: const Duration(milliseconds: 80),
      );
    });

    // Returns the state seen after [wait], then answers the request.
    Future<ServerWait> stateAfter(
      WidgetTester tester,
      Duration wait, {
      http.Response? reply,
    }) async {
      final pending = api.get('/api/x');
      await tester.pump(wait);
      final seen = api.serverWait.value;
      answers.last.complete(reply ?? http.Response('{}', 200));
      try {
        await pending;
      } on ApiException {
        // The state was already read.
      }
      return seen;
    }

    const shortWait = Duration(milliseconds: 40);
    const longWait = Duration(milliseconds: 120);

    testWidgets('a server that just answered is slow, never waking', (
      tester,
    ) async {
      expect(await stateAfter(tester, shortWait), ServerWait.waking);
      expect(await stateAfter(tester, shortWait), ServerWait.none);
      expect(await stateAfter(tester, longWait), ServerWait.slow);
      expect(api.serverWait.value, ServerWait.none);
    });

    testWidgets('a server quiet for long enough may be waking again', (
      tester,
    ) async {
      api = ApiClient(
        client: MockClient((_) {
          final answer = Completer<http.Response>();
          answers.add(answer);
          return answer.future;
        }),
        baseUrl: 'http://test.local',
        slowAfter: const Duration(milliseconds: 20),
        longWaitAfter: const Duration(milliseconds: 80),
        awakeFor: Duration.zero,
      );
      expect(await stateAfter(tester, shortWait), ServerWait.waking);
      expect(await stateAfter(tester, shortWait), ServerWait.waking);
    });

    testWidgets('every request waiting past the second mark shows slow', (
      tester,
    ) async {
      expect(await stateAfter(tester, longWait), ServerWait.slow);
      expect(await stateAfter(tester, longWait), ServerWait.slow);
      expect(api.serverWait.value, ServerWait.none);
    });

    testWidgets('one long wait shows slow while a newer one is waking', (
      tester,
    ) async {
      final first = api.get('/api/a');
      await tester.pump(const Duration(milliseconds: 60));
      final second = api.get('/api/b');
      await tester.pump(const Duration(milliseconds: 40));
      expect(api.serverWait.value, ServerWait.slow);

      answers.first.complete(http.Response('{}', 200));
      await first;
      expect(api.serverWait.value, ServerWait.waking);

      answers.last.complete(http.Response('{}', 200));
      await second;
      expect(api.serverWait.value, ServerWait.none);
    });

    testWidgets('a quick answer after a slow one shows nothing', (
      tester,
    ) async {
      await stateAfter(tester, longWait);
      expect(await stateAfter(tester, Duration.zero), ServerWait.none);
    });
  });

  test(
    "the host's unavailable page gives the server-unavailable message",
    () async {
      for (final status in [502, 503, 504]) {
        final api = clientReturning(
          (_) async =>
              http.Response('<html>Service Unavailable</html>', status),
        );
        await expectLater(
          api.get('/api/x'),
          throwsA(
            isA<ApiException>()
                .having((e) => e.message, 'message', ServerMessages.unavailable)
                .having((e) => e.statusCode, 'statusCode', status),
          ),
        );
      }
    },
  );

  test('a 503 with the server\'s own message keeps that message', () async {
    final api = clientReturning(
      (_) async => http.Response(jsonEncode({'error': 'Try later'}), 503),
    );
    await expectLater(
      api.get('/api/x'),
      throwsA(
        isA<ApiException>().having((e) => e.message, 'message', 'Try later'),
      ),
    );
  });

  test('server-down messages are listed for the plug icon', () {
    expect(ServerMessages.all, {
      'The server took too long to respond.',
      "You're offline or the server can't be reached.",
      'The server is unavailable right now. Try again in a minute.',
      "The server's reply couldn't be read. Try again in a moment.",
    });
  });

  test(
    'an empty or unreadable reply to a GET is an error, not a crash',
    () async {
      for (final body in ['', '{"listings": [']) {
        final api = ApiClient(
          baseUrl: 'http://test',
          client: MockClient((_) async => http.Response(body, 200)),
        );
        await expectLater(
          api.get('/api/listings'),
          throwsA(
            isA<ApiException>().having(
              (e) => e.message,
              'message',
              ServerMessages.unreadable,
            ),
          ),
        );
      }
    },
  );

  test('an empty reply to a POST or DELETE is still fine', () async {
    final api = ApiClient(
      baseUrl: 'http://test',
      client: MockClient((_) async => http.Response('', 200)),
    );
    expect(await api.delete('/api/notifications'), isNull);
  });

  group('after a timeout', () {
    late List<Completer<http.Response>> answers;
    late ApiClient api;

    setUp(() {
      answers = [];
      api = ApiClient(
        client: MockClient((_) {
          final answer = Completer<http.Response>();
          answers.add(answer);
          return answer.future;
        }),
        baseUrl: 'http://test.local',
        timeout: const Duration(milliseconds: 150),
        slowAfter: const Duration(milliseconds: 20),
        longWaitAfter: const Duration(milliseconds: 20),
      );
    });

    // Lets [request] run into the timeout, [left] from now.
    Future<void> timesOut(
      WidgetTester tester,
      Future<dynamic> request, {
      Duration left = const Duration(milliseconds: 150),
    }) async {
      final failed = expectLater(
        request,
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            ServerMessages.timeout,
          ),
        ),
      );
      await tester.pump(left);
      await failed;
    }

    testWidgets('the banner hides, even for other requests still waiting', (
      tester,
    ) async {
      final first = api.get('/api/a');
      await tester.pump(const Duration(milliseconds: 60));
      final second = api.get('/api/b');
      await tester.pump(const Duration(milliseconds: 40));
      expect(api.serverWait.value, isNot(ServerWait.none));

      await timesOut(tester, first, left: const Duration(milliseconds: 50));
      expect(api.serverWait.value, ServerWait.none);

      answers.last.complete(http.Response('{}', 200));
      await second;
    });

    testWidgets(
      'a reply to a request sent before the timeout keeps it hidden',
      (tester) async {
        final first = api.get('/api/a');
        await tester.pump(const Duration(milliseconds: 60));
        final older = api.get('/api/b');
        await timesOut(tester, first, left: const Duration(milliseconds: 90));

        final newer = api.get('/api/c');
        await tester.pump(const Duration(milliseconds: 40));
        answers[1].complete(http.Response('{}', 200));
        await older;
        expect(api.serverWait.value, ServerWait.none);

        answers.last.complete(http.Response('{}', 200));
        await newer;
        expect(api.serverWait.value, ServerWait.none);
      },
    );

    testWidgets('new slow requests show no banner until the server answers', (
      tester,
    ) async {
      await timesOut(tester, api.get('/api/a'));

      final waiting = api.get('/api/b');
      await tester.pump(const Duration(milliseconds: 60));
      expect(api.serverWait.value, ServerWait.none);
      answers.last.complete(http.Response('{}', 200));
      await waiting;

      final next = api.get('/api/c');
      await tester.pump(const Duration(milliseconds: 60));
      expect(api.serverWait.value, ServerWait.slow);
      answers.last.complete(http.Response('{}', 200));
      await next;
      expect(api.serverWait.value, ServerWait.none);
    });

    testWidgets("the host's unavailable page also brings the banner back", (
      tester,
    ) async {
      await timesOut(tester, api.get('/api/a'));

      final down = api.get('/api/b');
      await tester.pump();
      answers.last.complete(http.Response('<html>Unavailable</html>', 503));
      await expectLater(down, throwsA(isA<ApiException>()));

      final next = api.get('/api/c');
      await tester.pump(const Duration(milliseconds: 60));
      expect(api.serverWait.value, isNot(ServerWait.none));
      answers.last.complete(http.Response('{}', 200));
      await next;
    });
  });

  test('wakeUp calls the health check without the saved token', () async {
    late http.Request sent;
    final api = slowClient((request) async {
      sent = request;
      return http.Response(jsonEncode({'status': 'ok'}), 200);
    });

    await api.wakeUp();

    expect(sent.method, 'GET');
    expect(sent.url.toString(), 'http://test.local/api/health');
    expect(sent.headers.containsKey('Authorization'), isFalse);
  });

  test('wakeUp ignores errors and never reports an expired session', () async {
    var expired = 0;
    final api = ApiClient(
      client: MockClient((_) async => http.Response('{}', 401)),
      baseUrl: 'http://test.local',
      tokenReader: () async => 'saved-token',
      onUnauthorized: () => expired++,
    );
    await api.wakeUp();

    final down = clientReturning((_) async => throw http.ClientException('x'));
    await down.wakeUp();

    expect(expired, 0);
  });
}
