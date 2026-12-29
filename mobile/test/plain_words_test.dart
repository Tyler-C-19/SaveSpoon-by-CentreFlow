import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/core/widgets/dialog_buttons.dart';

void main() {
  const pressed = {WidgetState.pressed};

  Future<ButtonStyle> themeOf(WidgetTester tester, {bool popup = false}) async {
    final button = TextButton(onPressed: () {}, child: const Text('Words'));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Center(
            child: popup ? DialogButtons(mainFirst: [button]) : button,
          ),
        ),
      ),
    );
    return TextButtonTheme.of(tester.element(find.byType(TextButton))).style!;
  }

  double opacity(WidgetTester tester) => tester
      .widgetList<Opacity>(
        find.ancestor(of: find.text('Words'), matching: find.byType(Opacity)),
      )
      .fold(1, (all, one) => all * one.opacity);

  testWidgets('a plain-word link only lightens while pressed', (tester) async {
    final style = await themeOf(tester);
    expect(style.overlayColor!.resolve(pressed), Colors.transparent);
    expect(style.splashFactory, NoSplash.splashFactory);
    final press = await tester.startGesture(
      tester.getCenter(find.text('Words')),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(opacity(tester), 0.55);
    await press.up();
    await tester.pumpAndSettle();
    expect(opacity(tester), 1);
  });

  testWidgets('a pop-up button keeps its highlight', (tester) async {
    final style = await themeOf(tester, popup: true);
    expect(style.overlayColor!.resolve(pressed)!.a, greaterThan(0));
    expect(style.splashFactory, isNot(NoSplash.splashFactory));
    final press = await tester.startGesture(
      tester.getCenter(find.text('Words')),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(opacity(tester), 1);
    await press.up();
    await tester.pumpAndSettle();
  });
}
