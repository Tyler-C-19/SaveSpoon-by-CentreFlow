import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/features/listings/data/listing_repository.dart';
import 'package:savespoon/features/listings/domain/listing.dart';
import 'package:savespoon/features/listings/domain/listing_repeat.dart';
import 'package:savespoon/features/listings/presentation/pages/add_listing_page.dart';
import 'package:savespoon/features/listings/presentation/pages/relist_page.dart';
import 'package:savespoon/features/listings/presentation/pages/vendor_listing_page.dart';
import 'package:savespoon/features/listings/presentation/widgets/listing_card.dart';
import 'package:savespoon/features/listings/presentation/widgets/repeat_settings.dart';

import 'listing_form_helpers.dart';

void main() {
  group('Add a Listing', () {
    testWidgets('repeat settings open with every day and the stock, and save', (
      tester,
    ) async {
      final sent = <SentRequest>[];
      await pumpRouted(
        tester,
        fakeListingServer(sent, listingJson()),
        () => addListingPage(morning),
      );
      await fillListingForm(tester);
      expect(find.byKey(const ValueKey('repeat-details')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('repeat-switch')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('repeat-details')), findsOneWidget);
      final stock = tester.widget<EditableText>(
        find.descendant(
          of: find.byKey(const ValueKey('repeat-stock')),
          matching: find.byType(EditableText),
        ),
      );
      expect(stock.controller.text, '6');

      await tester.tap(find.byKey(const ValueKey('repeat-day-6')));
      await tester.tap(find.byKey(const ValueKey('repeat-day-7')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Listing'));
      await tester.pumpAndSettle();

      final create = sent.singleWhere((item) => item.method == 'POST');
      expect(create.body!['repeat'], {
        'days': [1, 2, 3, 4, 5],
        'quantity': 6,
      });
    });

    testWidgets('repeating with no days chosen is not saved', (tester) async {
      final sent = <SentRequest>[];
      await pumpRouted(
        tester,
        fakeListingServer(sent, listingJson()),
        () => addListingPage(morning),
      );
      await fillListingForm(tester);
      await tester.tap(find.byKey(const ValueKey('repeat-switch')));
      await tester.pumpAndSettle();
      for (var day = 1; day <= 7; day++) {
        await tester.tap(find.byKey(ValueKey('repeat-day-$day')));
      }
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Listing'));
      await tester.pumpAndSettle();
      expect(find.text('Choose at least one day.'), findsOneWidget);
      expect(sent.where((item) => item.method == 'POST'), isEmpty);
    });

    testWidgets('turning repeat off hides its settings again', (tester) async {
      await pumpRouted(
        tester,
        fakeListingServer([], listingJson()),
        () => addListingPage(morning),
      );
      await tester.tap(find.byKey(const ValueKey('repeat-switch')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('repeat-switch')));
      await tester.pump(const Duration(milliseconds: 100));
      // Folds closed rather than vanishing at once.
      expect(find.byKey(const ValueKey('repeat-details')), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('repeat-details')), findsNothing);
    });
  });

  group('Edit Listing', () {
    testWidgets('Edit Listing can turn repeating on by itself', (tester) async {
      final sent = <SentRequest>[];
      final json = listingJson(
        start: DateTime(2026, 11, 7, 17),
        end: DateTime(2026, 11, 7, 19),
      );
      await pumpRouted(
        tester,
        fakeListingServer(sent, json),
        () => AddListingPage(
          now: () => morning,
          editing: Listing.fromJson(json),
          timePicker: (context, initial) async => initial,
        ),
      );
      await tester.tap(find.byKey(const ValueKey('repeat-switch')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();

      expect(sent.where((item) => item.method == 'PATCH'), isEmpty);
      final put = sent.singleWhere((item) => item.method == 'PUT');
      expect(put.path, '/api/listings/l1/repeat');
      expect(put.body, {
        'days': [1, 2, 3, 4, 5, 6, 7],
        'quantity': 6,
      });
    });
  });

  group('Relist Item', () {
    testWidgets('turning repeat on while relisting saves it too', (
      tester,
    ) async {
      final sent = <SentRequest>[];
      final ended = Listing.fromJson(
        listingJson(
          start: DateTime(2026, 11, 6, 7),
          end: DateTime(2026, 11, 6, 9),
        ),
      );
      await pumpRouted(
        tester,
        fakeListingServer(sent, listingJson()),
        () => RelistPage(
          listing: ended,
          now: () => morning,
          timePicker: (context, initial) async => initial,
        ),
      );
      await tester.enterText(find.bySemanticsLabel('Stock'), '10');
      await tester.tap(find.byKey(const ValueKey('repeat-switch')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Relist Item'));
      await tester.pumpAndSettle();

      final put = sent.singleWhere((item) => item.method == 'PUT');
      expect(put.body!['quantity'], 10);
    });

    testWidgets('a relisted item whose repeat fails to save still closes '
        'the page and says so', (tester) async {
      final sent = <SentRequest>[];
      final json = listingJson(
        start: DateTime(2026, 11, 6, 7),
        end: DateTime(2026, 11, 6, 9),
      );
      await pumpRouted(
        tester,
        fakeListingServer(sent, json, repeatFails: true),
        () => VendorListingPage(
          listingId: 'l1',
          initial: Listing.fromJson(json),
          now: () => morning,
          onRelist: (context, listing) => Navigator.of(context).push<Listing>(
            MaterialPageRoute(
              builder: (_) => RelistPage(listing: listing, now: () => morning),
            ),
          ),
        ),
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Relist'));
      await tester.pumpAndSettle();
      await tester.enterText(find.bySemanticsLabel('Stock'), '10');
      await tester.tap(find.byKey(const ValueKey('repeat-switch')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Relist Item'));
      await tester.pumpAndSettle();

      expect(find.byType(RelistPage), findsNothing);
      expect(find.textContaining("Couldn't relist"), findsNothing);
      expect(
        find.text(
          "Nasi Lemak is relisted, but its repeat settings weren't saved. "
          'Server is busy.',
        ),
        findsOneWidget,
      );
      expect(sent.where((item) => item.method == 'POST'), hasLength(1));
    });
  });

  group('vendor listing page', () {
    testWidgets('shows the repeat days and changes them in a sheet', (
      tester,
    ) async {
      final sent = <SentRequest>[];
      final json = listingJson(
        repeat: {
          'days': [1, 2, 3, 4, 5],
          'quantity': 20,
        },
      );
      await pumpRouted(
        tester,
        fakeListingServer(sent, json),
        () => VendorListingPage(
          listingId: 'l1',
          initial: Listing.fromJson(json),
          now: () => morning,
          onRelist: (_, _) async => null,
        ),
      );
      expect(find.text('Weekdays · 20 each'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('change-repeat')));
      await tester.pumpAndSettle();
      expect(find.text('Repeat Nasi Lemak'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byKey(const ValueKey('repeat-switch')),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('save-repeat')));
      await tester.pumpAndSettle();

      final put = sent.singleWhere((item) => item.method == 'PUT');
      expect(put.body, {'days': <Object>[]});
      expect(find.text('Nasi Lemak no longer repeats.'), findsOneWidget);
    });

    testWidgets('a listing that does not repeat says Off with Set Up', (
      tester,
    ) async {
      final json = listingJson();
      await pumpRouted(
        tester,
        fakeListingServer([], json),
        () => VendorListingPage(
          listingId: 'l1',
          initial: Listing.fromJson(json),
          now: () => morning,
          onRelist: (_, _) async => null,
        ),
      );
      expect(find.text('Off'), findsOneWidget);
      expect(
        find.text('Relist it yourself after each pickup ends.'),
        findsOneWidget,
      );
      expect(find.text('Set Up'), findsOneWidget);
      await tester.tap(find.text('Off'));
      await tester.pumpAndSettle();
      expect(find.text('Repeat Nasi Lemak'), findsOneWidget);
    });
  });

  testWidgets('the card fades in the repeat icon when repeating changes', (
    tester,
  ) async {
    Future<void> show(Map<String, dynamic>? repeat) => tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: SizedBox(
            width: 200,
            height: 300,
            child: ListingCard(
              listing: Listing.fromJson(listingJson(repeat: repeat)),
            ),
          ),
        ),
      ),
    );
    await show(null);
    expect(find.byIcon(Icons.schedule), findsOneWidget);
    await show({
      'days': [1],
      'quantity': 5,
    });
    await tester.pump(const Duration(milliseconds: 100));
    final fade = tester.widget<FadeTransition>(
      find
          .ancestor(
            of: find.byIcon(Icons.event_repeat),
            matching: find.byType(FadeTransition),
          )
          .first,
    );
    expect(fade.opacity.value, inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.schedule), findsNothing);
    expect(find.byIcon(Icons.event_repeat), findsOneWidget);
  });

  group('repeat model', () {
    test('days read as a short label', () {
      ListingRepeat repeat(List<int> days) =>
          ListingRepeat(days: days, quantity: 5);
      expect(repeat(ListingRepeat.everyDay).daysLabel, 'Every day');
      expect(repeat([5, 1, 2, 3, 4]).daysLabel, 'Weekdays');
      expect(repeat([6, 7]).daysLabel, 'Weekends');
      expect(repeat([5, 1, 3]).label, 'Mon, Wed, Fri · 5 each');
    });

    test('no days or no stock means no repeat', () {
      expect(ListingRepeat.fromJson(null), isNull);
      expect(ListingRepeat.fromJson({'days': <int>[], 'quantity': 5}), isNull);
      expect(
        ListingRepeat.fromJson({
          'days': [1],
          'quantity': 5,
        })!.days,
        [1],
      );
    });

    test('a draft knows when it differs from what was saved', () {
      final saved = ListingRepeat(days: const [1, 3], quantity: 5);
      final draft = RepeatDraft(saved);
      addTearDown(draft.dispose);
      expect(draft.changedFrom(saved), isFalse);
      draft.days.add(5);
      expect(draft.changedFrom(saved), isTrue);
      draft.on = false;
      expect(draft.value, isNull);
      expect(draft.changedFrom(saved), isTrue);
      expect(draft.changedFrom(null), isFalse);
    });
  });

  group('no overflow', () {
    for (final width in [320.0, 360.0, 411.0]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        testWidgets('repeat settings at $width x$scale', (tester) async {
          tester.view.physicalSize = Size(width, 2400);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final ended = Listing.fromJson(
            listingJson(
              start: DateTime(2026, 11, 6, 7),
              end: DateTime(2026, 11, 6, 9),
              repeat: {
                'days': [1, 3, 5],
                'quantity': 20,
              },
            ),
          );
          await tester.pumpWidget(
            Provider<ListingRepository>(
              create: (_) => ListingRepository(
                ApiClient(client: fakeListingServer([], listingJson())),
              ),
              child: MaterialApp(
                theme: AppTheme.light,
                home: MediaQuery(
                  data: MediaQueryData(
                    size: Size(width, 2400),
                    textScaler: TextScaler.linear(scale),
                  ),
                  child: RelistPage(listing: ended, now: () => morning),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('repeat-details')), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}
