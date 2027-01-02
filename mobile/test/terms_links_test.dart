import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savespoon/features/auth/presentation/widgets/terms_links.dart';

void main() {
  late List<Uri> opened;
  late bool succeeds;
  late bool ticked;

  setUp(() {
    opened = [];
    succeeds = true;
    ticked = false;
    final previous = openWebPage;
    openWebPage = (uri) async {
      opened.add(uri);
      return succeeds;
    };
    addTearDown(() => openWebPage = previous);
  });

  Future<void> pumpTick(WidgetTester tester, {double width = 800}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: StatefulBuilder(
                builder: (context, setState) => TermsAgreementTick(
                  value: ticked,
                  onChanged: (value) => setState(() => ticked = value),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Finder link(String label) => find.byWidgetPredicate(
    (widget) =>
        widget is InkWell &&
        widget.key is ValueKey<String> &&
        (widget.key! as ValueKey<String>).value.startsWith('$label '),
  );

  Offset centerOfWord(WidgetTester tester, String word) =>
      tester.getRect(link(word).first).center;

  testWidgets('the line reads as one sentence', (tester) async {
    await pumpTick(tester);

    expect(find.text(termsAgreementLabel), findsOneWidget);
  });

  testWidgets('the checkbox ticks and unticks', (tester) async {
    await pumpTick(tester);

    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    expect(ticked, isTrue);

    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    expect(ticked, isFalse);
    expect(opened, isEmpty);
  });

  testWidgets('the checkbox and both links are at least 48 by 48', (
    tester,
  ) async {
    await pumpTick(tester);

    final box = tester.getSize(find.byType(Checkbox));
    expect(box.width, greaterThanOrEqualTo(48));
    expect(box.height, greaterThanOrEqualTo(48));
    for (final label in ['Terms', 'Privacy Policy']) {
      expect(link(label), findsOneWidget);
      final size = tester.getSize(link(label));
      expect(size.height, greaterThanOrEqualTo(48));
      expect(size.width, greaterThanOrEqualTo(48));
    }
  });

  testWidgets('a tap above or below the linked word still opens the page', (
    tester,
  ) async {
    await pumpTick(tester);

    final area = tester.getRect(link('Terms'));
    await tester.tapAt(Offset(area.center.dx, area.top + 2));
    await tester.tapAt(Offset(area.center.dx, area.bottom - 2));
    await tester.pump();

    expect(opened, [termsUri, termsUri]);
    expect(ticked, isFalse);
  });

  testWidgets('the links open the Terms and Privacy pages', (tester) async {
    await pumpTick(tester);

    await tester.tapAt(centerOfWord(tester, 'Terms'));
    await tester.tapAt(centerOfWord(tester, 'Privacy Policy'));
    await tester.pump();

    expect(opened, [
      Uri.parse('https://www.savespoon.com/terms/'),
      Uri.parse('https://www.savespoon.com/privacy/'),
    ]);
    expect(ticked, isFalse);
  });

  testWidgets('the plain words do not tick the box', (tester) async {
    await pumpTick(tester);

    await tester.tapOnText(find.textRange.ofSubstring('I agree'));
    await tester.tapOnText(find.textRange.ofSubstring(' and '));
    await tester.pump();

    expect(ticked, isFalse);
    expect(opened, isEmpty);
  });

  testWidgets('a wrapped link keeps a tap area on each line', (tester) async {
    await pumpTick(tester, width: 300);

    final pieces = link('Privacy Policy');
    expect(pieces, findsNWidgets(2));
    for (final piece in pieces.evaluate()) {
      await tester.tapAt(tester.getRect(find.byWidget(piece.widget)).center);
    }
    await tester.pump();

    expect(opened, [privacyUri, privacyUri]);
  });

  testWidgets('screen readers hear the checkbox label and two links', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpTick(tester);

    expect(
      tester.getSemantics(find.byType(Checkbox)),
      matchesSemantics(
        label: termsAgreementLabel,
        hasCheckedState: true,
        hasEnabledState: true,
        isEnabled: true,
        isFocusable: true,
        hasTapAction: true,
        hasFocusAction: true,
      ),
    );
    for (final label in ['Terms', 'Privacy Policy']) {
      expect(
        tester.getSemantics(link(label)),
        matchesSemantics(
          label: label,
          isLink: true,
          isFocusable: true,
          hasTapAction: true,
          hasFocusAction: true,
        ),
      );
    }
    semantics.dispose();
  });

  testWidgets('a page that cannot open shows a message', (tester) async {
    succeeds = false;
    await pumpTick(tester);

    await tester.tapAt(centerOfWord(tester, 'Terms'));
    await tester.pump();

    expect(find.text(websiteFailed), findsOneWidget);
  });

  testWidgets('a pressed link lightens its own words, with no highlight', (
    tester,
  ) async {
    await pumpTick(tester);
    double shade(String word) {
      final spans = <TextSpan>[];
      tester
          .widget<RichText>(
            find.descendant(
              of: find.text(termsAgreementLabel),
              matching: find.byType(RichText),
            ),
          )
          .text
          .visitChildren((span) {
            spans.add(span as TextSpan);
            return true;
          });
      return spans.singleWhere((span) => span.text == word).style!.color!.a;
    }

    expect(shade('Terms'), 1);
    final press = await tester.startGesture(centerOfWord(tester, 'Terms'));
    await tester.pump(const Duration(milliseconds: 200));

    expect(shade('Terms'), closeTo(0.55, 0.01));
    expect(shade('Privacy Policy'), 1);
    final ink = tester.widget<InkWell>(link('Terms').first);
    expect(
      ink.overlayColor!.resolve({WidgetState.pressed}),
      Colors.transparent,
    );
    expect(ink.splashFactory, NoSplash.splashFactory);

    await press.up();
    await tester.pumpAndSettle();
    expect(shade('Terms'), 1);
    expect(opened, [termsUri]);
  });
}
