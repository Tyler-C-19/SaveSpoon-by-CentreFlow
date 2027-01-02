import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:savespoon/features/auth/presentation/pages/splash_page.dart';
import 'package:savespoon/features/home/presentation/widgets/role_shell.dart';
import 'package:savespoon/features/onboarding/presentation/nav_tour.dart';
import 'package:savespoon/main.dart';

import 'helpers.dart';

Future<void> _size(WidgetTester tester, Size size, {double text = 1.0}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

// Every word of [text] sits on one line: none is split.
void expectWholeWords(WidgetTester tester, Finder finder, String text) {
  final paragraph = tester.renderObject<RenderParagraph>(finder);
  var start = 0;
  for (final word in text.split(' ')) {
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: start, extentOffset: start + word.length),
    );
    expect(
      boxes.map((box) => box.top.round()).toSet().length,
      1,
      reason: '"$word" split',
    );
    start += word.length + 1;
  }
}

const sizes = [
  (Size(320, 640), 1.0),
  (Size(360, 640), 1.0),
  (Size(360, 640), 1.5),
  (Size(360, 640), 2.0),
  (Size(384, 832), 1.0),
  (Size(411, 914), 1.3),
  (Size(411, 914), 2.0),
];

void main() {
  testWidgets('signed in, Home fades in over the splash with no blank frame', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      SaveSpoonApp(
        storage: FakeTokenStorage(
          token: 'saved',
          userJson: jsonEncode(userJson),
        ),
        httpClient: MockClient((request) async {
          if (request.url.path == '/api/auth/me') {
            return jsonResponse({'user': userJson});
          }
          if (request.url.path == '/api/cart') {
            return jsonResponse({
              'cart': {'items': [], 'total': 0, 'warnings': []},
            });
          }
          return jsonResponse({'listings': [], 'listingIds': []});
        }),
        googleAuth: FakeGoogleAuth(),
      ),
    );
    var both = false;
    for (var i = 0; i < 120 && !both; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      both =
          find.byType(SplashPage).evaluate().isNotEmpty &&
          find.byType(RoleShell).evaluate().isNotEmpty;
    }
    expect(both, isTrue, reason: 'the splash stays under Home as it fades in');
    await tester.pumpAndSettle();
    expect(find.byType(SplashPage), findsNothing);
    expect(find.byType(RoleShell), findsOneWidget);
  });

  group('tour', () {
    Widget shell(Widget tour) => MaterialApp(
      home: Stack(
        children: [
          Scaffold(
            appBar: AppBar(
              actions: [SizedBox(key: TourKeys.header, width: 100, height: 48)],
            ),
            body: const SizedBox.expand(),
            bottomNavigationBar: SizedBox(key: TourKeys.bar, height: 64),
          ),
          Positioned.fill(child: tour),
        ],
      ),
    );

    for (final (size, text) in sizes) {
      testWidgets('Skip Tour stays in view at ${size.width} x$text', (
        tester,
      ) async {
        await _size(tester, size, text: text);
        await tester.pumpWidget(
          shell(NavTour(steps: customerTour, tabCount: 4, onDone: () {})),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        for (final key in ['tour-skip', 'tour-next', 'tour-count-0']) {
          final rect = tester.getRect(find.byKey(ValueKey(key)));
          expect(rect.top, greaterThanOrEqualTo(0), reason: key);
          expect(rect.bottom, lessThanOrEqualTo(size.height - 64), reason: key);
        }
        await tester.tap(find.byKey(const ValueKey('tour-next')));
        await tester.pump(const Duration(milliseconds: 150));
        expect(tester.takeException(), isNull);
        await tester.pumpAndSettle();
        expect(find.text('2 of ${customerTour.length}'), findsOneWidget);
      });
    }
  });
}
