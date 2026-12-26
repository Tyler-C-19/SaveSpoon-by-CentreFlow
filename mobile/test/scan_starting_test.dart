import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/features/vendor_orders/presentation/pages/scan_pickup_page.dart';

Future<void> _show(WidgetTester tester, {bool showText = true}) =>
    tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(body: CameraStartingCover(showText: showText)),
      ),
    );

double _textOpacity(WidgetTester tester) => tester
    .widget<AnimatedOpacity>(find.byKey(const ValueKey('camera-starting-text')))
    .opacity;

void main() {
  testWidgets('before the camera answers, the viewfinder is already there', (
    tester,
  ) async {
    await _show(tester);

    expect(find.byType(ScanFrame), findsOneWidget);
    final dark = tester.widget<ColoredBox>(
      find
          .descendant(
            of: find.byType(CameraStartingCover),
            matching: find.byType(ColoredBox),
          )
          .first,
    );
    expect(dark.color, AppTheme.light.colorScheme.scrim);
    expect(_textOpacity(tester), 0);
  });

  testWidgets('"Starting camera…" fades in only when the camera is slow', (
    tester,
  ) async {
    await _show(tester);

    await tester.pump(CameraStartingCover.textDelay * 0.5);
    expect(_textOpacity(tester), 0);
    await tester.pump(CameraStartingCover.textDelay);
    expect(_textOpacity(tester), 1);
    expect(find.text(CameraStartingCover.text), findsOneWidget);
  });

  testWidgets('no text while the camera is off for typing a code', (
    tester,
  ) async {
    await _show(tester, showText: false);

    await tester.pump(CameraStartingCover.textDelay * 2);
    expect(_textOpacity(tester), 0);
  });
}
