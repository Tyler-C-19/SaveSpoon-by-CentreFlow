import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/core/utils/large_text.dart';
import 'package:savespoon/core/utils/text_breaks.dart';
import 'package:savespoon/core/widgets/dialog_buttons.dart';
import 'package:savespoon/core/widgets/load_error.dart';
import 'package:savespoon/core/widgets/readable_width.dart';
import 'package:savespoon/core/widgets/scaled_icons.dart';
import 'package:savespoon/core/widgets/switch_row.dart';
import 'package:savespoon/core/widgets/setting_off_note.dart';

const sizes = [
  (320.0, 640.0, 1.0),
  (360.0, 640.0, 1.0),
  (360.0, 640.0, 1.5),
  (360.0, 640.0, 2.0),
  (384.0, 832.0, 1.3),
  (411.0, 914.0, 1.3),
  (411.0, 914.0, 2.0),
];

Future<void> _size(
  WidgetTester tester,
  double width,
  double height,
  double scale,
) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

Widget _app(Widget home) => MaterialApp(
  theme: AppTheme.light,
  builder: (context, child) => ScaledIcons(child: child!),
  home: home,
);

void main() {
  testWidgets("Android's 1.5 font setting counts as large text", (
    tester,
  ) async {
    late bool large;
    late bool compactAt13;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(411, 900),
          textScaler: _AndroidCurve(),
        ),
        child: Builder(
          builder: (context) {
            large = LargeText.isLarge(context);
            return MediaQuery(
              data: const MediaQueryData(
                size: Size(411, 900),
                textScaler: TextScaler.linear(1.3),
              ),
              child: Builder(
                builder: (context) {
                  compactAt13 = LargeText.isLarge(context);
                  return const SizedBox();
                },
              ),
            );
          },
        ),
      ),
    );
    expect(large, isTrue);
    expect(compactAt13, isFalse);
  });

  testWidgets('a switch row answers its switch, not its words', (tester) async {
    await _size(tester, 360, 640, 1);
    var on = false;
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SwitchRow(
              switchKey: const ValueKey('row-switch'),
              title: const Text('Repeat This Listing'),
              value: on,
              onChanged: (value) => setState(() => on = value),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Repeat This Listing'));
    await tester.pumpAndSettle();
    expect(on, isFalse);
    await tester.tap(find.byKey(const ValueKey('row-switch')));
    await tester.pumpAndSettle();
    expect(on, isTrue);
  });

  for (final (width, height, scale) in sizes) {
    testWidgets('an error state keeps Try Again above the nav bar at '
        '$width x$scale', (tester) async {
      await _size(tester, width, height, scale);
      const navBar = 120.0;
      await tester.pumpWidget(
        _app(
          MediaQuery(
            data: MediaQueryData(
              size: Size(width, height),
              textScaler: TextScaler.linear(scale),
              padding: const EdgeInsets.only(bottom: navBar),
            ),
            child: Scaffold(
              body: CustomScrollView(
                slivers: [
                  const SliverToBoxAdapter(
                    child: SizedBox(height: 260, child: Text('My Orders')),
                  ),
                  SliverStateArea(
                    child: LoadError(
                      title: "Couldn't load your orders",
                      message:
                          "The server's reply couldn't be read. Try again in "
                          'a moment.',
                      onRetry: () {},
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final button = tester.getRect(find.text('Try Again'));
      expect(button.bottom, lessThanOrEqualTo(height - navBar));
      expect(button.top, greaterThan(260));
      await tester.tap(find.text('Try Again'));
    });
  }

  testWidgets('on a foldable a dialog dims the margins too', (tester) async {
    await _size(tester, 790, 820, 1);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        navigatorObservers: [ScrimObserver()],
        builder: (context, child) => ReadableWidth(child: child!),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Log Out?'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Cancel'),
                      ),
                    ],
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    expect(ReadableWidth.scrim.value, isNull);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(ReadableWidth.scrim.value, isNotNull);
    final margin = tester.widget<AnimatedContainer>(
      find.byType(AnimatedContainer).first,
    );
    expect(
      (margin.decoration as BoxDecoration?)?.color,
      isNot(Colors.transparent),
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(ReadableWidth.scrim.value, isNull);
  });

  testWidgets('a closed sheet leaves the foldable margins undimmed', (
    tester,
  ) async {
    await _size(tester, 790, 820, 1);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        navigatorObservers: [ScrimObserver()],
        builder: (context, child) => ReadableWidth(child: child!),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  builder: (_) => const SizedBox(height: 200),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(ReadableWidth.scrim.value, isNotNull);
    await tester.tapAt(const Offset(395, 50));
    await tester.pumpAndSettle();
    expect(ReadableWidth.scrim.value, isNull);
  });

  testWidgets('the Turn On button is 48 dp to tap', (tester) async {
    await _size(tester, 360, 780, 1);
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: SettingOffNote(
              icon: Icons.notifications_off_outlined,
              label: 'Notifications',
              caption: 'No alerts on this phone.',
              actionLabel: 'Turn On',
              onAction: () {},
            ),
          ),
        ),
      ),
    );
    final handle = tester.ensureSemantics();
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });

  testWidgets('dialog words and text buttons keep their contrast', (
    tester,
  ) async {
    await _size(tester, 360, 780, 1);
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => AlertDialog(
                    title: const Text('Log Out?'),
                    content: Text(
                      "This can't be undone.",
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    actions: [
                      DialogButtons(
                        mainFirst: [
                          FilledButton(
                            onPressed: () {},
                            child: const Text('Log Out'),
                          ),
                          TextButton(
                            onPressed: () {},
                            child: const Text('Cancel'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final handle = tester.ensureSemantics();
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });

  test('emails break only after "@" or "."', () {
    expect(
      breakableEmail('customer1@savespoon.test'),
      'customer1@\u200Bsavespoon.\u200Btest',
    );
    expect(
      withBreakableEmails('A code was sent to a.b@c.test.'),
      'A code was sent to a.\u200Bb@\u200Bc.\u200Btest.',
    );
    expect(unbroken('SaveSpoon AI'), 'SaveSpoon\u00A0AI');
  });
}

// Android 14's curve for its 1.5 font setting: small sizes grow by 1.5,
// larger ones less.
class _AndroidCurve extends TextScaler {
  const _AndroidCurve();

  static const _points = [
    (8.0, 12.0),
    (10.0, 15.0),
    (12.0, 18.0),
    (14.0, 20.0),
    (18.0, 24.0),
    (20.0, 26.0),
    (24.0, 30.0),
    (30.0, 35.0),
    (100.0, 100.0),
  ];

  @override
  double scale(double fontSize) {
    if (fontSize <= _points.first.$1) return fontSize * 1.5;
    for (var i = 1; i < _points.length; i++) {
      final (x1, y1) = _points[i];
      if (fontSize <= x1) {
        final (x0, y0) = _points[i - 1];
        return y0 + (y1 - y0) * (fontSize - x0) / (x1 - x0);
      }
    }
    return fontSize;
  }

  @override
  double get textScaleFactor => 1.5;

  @override
  bool operator ==(Object other) => other is _AndroidCurve;

  @override
  int get hashCode => 0;
}
