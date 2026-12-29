import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:savespoon/core/routing/app_router.dart';
import 'package:savespoon/features/auth/presentation/pages/login_page.dart';

import 'helpers.dart';

Finder field(String label) => find.widgetWithText(TextFormField, label);

Future<void> openLoginAt(
  WidgetTester tester, {
  required Size size,
  double scale = 1,
}) async {
  await startApp(
    tester,
    storage: FakeTokenStorage(),
    onRequest: (_) async => jsonResponse({'error': 'Log in.'}, 401),
  );
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  tester.view.physicalSize = size;
  await tester.pumpAndSettle();
}

Future<void> goTo(WidgetTester tester, String location, {Object? extra}) async {
  GoRouter.of(tester.element(find.byType(Scaffold).last))
      .go(location, extra: extra);
  await tester.pumpAndSettle();
}

int linesOf(WidgetTester tester, String text) {
  final paragraph = tester.renderObject<RenderParagraph>(find.text(text));
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: 0, extentOffset: text.length),
  );
  return boxes.map((box) => box.top.round()).toSet().length;
}

void main() {
  const sizes = [
    (Size(320, 568), 1.0),
    (Size(360, 640), 1.0),
    (Size(360, 640), 1.5),
    (Size(360, 640), 2.0),
    (Size(411, 731), 1.3),
    (Size(411, 731), 2.0),
  ];

  for (final (size, scale) in sizes) {
    final name = '${size.width.toInt()} x$scale';

    testWidgets('with the keyboard open at $name, the logo makes room', (
      tester,
    ) async {
      await openLoginAt(tester, size: size, scale: scale);
      await tester.tap(field('Email'));
      tester.view.viewInsets = FakeViewPadding(bottom: size.height * 0.4);
      addTearDown(tester.view.resetViewInsets);
      await tester.pump();
      await tester.pumpAndSettle();

      expect(tester.getSize(find.byKey(LoginPage.headerKey)).height, 0);
      final visibleBottom = size.height * 0.6;
      final button = tester.getRect(
        find.widgetWithText(FilledButton, 'Log In'),
      );
      final email = tester.getRect(field('Email'));
      expect(email.top, greaterThanOrEqualTo(0));
      expect(email.bottom, lessThanOrEqualTo(visibleBottom + 0.5));
      if (scale == 1.0) {
        expect(button.bottom, lessThanOrEqualTo(visibleBottom + 0.5));
      }
    });
  }

  testWidgets('back on a page opened on its own leads to login', (
    tester,
  ) async {
    await openLoginAt(tester, size: const Size(360, 640));
    await goTo(tester, AppRoutes.forgotPassword);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(LoginPage), findsOneWidget);
  });
}
