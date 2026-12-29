import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/features/listings/data/listing_repository.dart';
import 'package:savespoon/features/listings/domain/listing.dart';
import 'package:savespoon/features/listings/domain/listing_validators.dart';
import 'package:savespoon/features/listings/domain/pickup_times.dart';
import 'package:savespoon/features/listings/presentation/pages/add_listing_page.dart';
import 'package:savespoon/features/listings/presentation/pages/relist_page.dart';
import 'package:savespoon/features/listings/presentation/widgets/listing_card.dart';

import 'listing_form_helpers.dart';

void main() {
  group('pickup day', () {
    test('tomorrow is the default once today has no half hour left', () {
      expect(PickupTimes.defaultDay(morning), PickupDay.today);
      expect(
        PickupTimes.defaultDay(DateTime(2026, 11, 6, 23, 30)),
        PickupDay.today,
      );
      expect(PickupTimes.defaultDay(lateNight), PickupDay.tomorrow);
      expect(
        PickupTimes.defaultStartOn(PickupDay.tomorrow, lateNight),
        DateTime(2026, 11, 7),
      );
      expect(
        PickupTimes.defaultStartOn(PickupDay.today, morning),
        DateTime(2026, 11, 6, 10),
      );
    });

    test('a listing starting on a later date is a tomorrow listing', () {
      expect(
        PickupTimes.dayOf(DateTime(2026, 11, 7, 17), morning),
        PickupDay.tomorrow,
      );
      expect(
        PickupTimes.dayOf(DateTime(2026, 11, 6, 17), morning),
        PickupDay.today,
      );
    });

    testWidgets('a pickup tomorrow reads Tomorrow everywhere', (tester) async {
      final now = DateTime.now();
      final start = DateTime(now.year, now.month, now.day + 1, 17);
      late String label;
      late String today;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              label = pickupRangeLabel(
                context,
                start,
                start.add(const Duration(hours: 2)),
              );
              final soon = DateTime(now.year, now.month, now.day, 23, 59);
              today = pickupRangeLabel(context, soon, soon);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(label, 'Tomorrow, 5:00\u00A0PM - 7:00\u00A0PM');
      expect(today, startsWith('Today, '));
    });

    testWidgets('Tomorrow is picked out in the brand colour', (tester) async {
      late TextSpan tomorrow;
      late TextSpan today;
      late Color primary;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Builder(
            builder: (context) {
              primary = Theme.of(context).colorScheme.primary;
              tomorrow = highlightTomorrow(
                context,
                'Tomorrow, 5:00 PM - 7:00 PM',
                null,
              );
              today = highlightTomorrow(context, 'Today, 5:00 PM', null);
              return const SizedBox();
            },
          ),
        ),
      );
      final day = tomorrow.children!.first as TextSpan;
      expect(day.text, 'Tomorrow');
      expect(day.style!.color, primary);
      expect(tomorrow.toPlainText(), 'Tomorrow, 5:00 PM - 7:00 PM');
      expect(today.children, isNull);
    });
  });

  group('text limits', () {
    test('item names are 2 to 50 characters', () {
      expect(ListingValidators.title('A' * 50), isNull);
      expect(
        ListingValidators.title('A' * 51),
        'Item name must be 2 to 50 characters.',
      );
    });

    testWidgets('the name and description stop at their limits with a count', (
      tester,
    ) async {
      await pumpRouted(
        tester,
        fakeListingServer([], listingJson()),
        () => addListingPage(morning),
      );
      await tester.enterText(find.bySemanticsLabel('Item name'), 'N' * 60);
      await tester.enterText(
        find.bySemanticsLabel('Description (optional)'),
        'D' * 220,
      );
      await tester.pump();
      final fields = tester
          .widgetList<EditableText>(find.byType(EditableText))
          .toList();
      expect(fields[0].controller.text.length, 50);
      expect(fields[1].controller.text.length, 200);
      expect(find.text('50/50'), findsOneWidget);
      expect(find.text('200/200'), findsOneWidget);
    });
  });

  group('text limits', () {
    test('item names are 2 to 50 characters', () {
      expect(ListingValidators.title('A' * 50), isNull);
      expect(
        ListingValidators.title('A' * 51),
        'Item name must be 2 to 50 characters.',
      );
    });

    testWidgets('the name and description stop at their limits with a count', (
      tester,
    ) async {
      await pumpRouted(
        tester,
        fakeListingServer([], listingJson()),
        () => addListingPage(morning),
      );
      await tester.enterText(find.bySemanticsLabel('Item name'), 'N' * 60);
      await tester.enterText(
        find.bySemanticsLabel('Description (optional)'),
        'D' * 220,
      );
      await tester.pump();
      final fields = tester
          .widgetList<EditableText>(find.byType(EditableText))
          .toList();
      expect(fields[0].controller.text.length, 50);
      expect(fields[1].controller.text.length, 200);
      expect(find.text('50/50'), findsOneWidget);
      expect(find.text('200/200'), findsOneWidget);
    });
  });

  group('Add a Listing', () {
    testWidgets('a listing can be saved for tomorrow', (tester) async {
      final sent = <SentRequest>[];
      await pumpRouted(
        tester,
        fakeListingServer(sent, listingJson()),
        () => addListingPage(morning),
      );
      expect(find.text('Pickup Time'), findsOneWidget);
      expect(shownPickupDay(tester), PickupDay.today);
      await fillListingForm(tester);
      await tester.tap(find.text('Tomorrow'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Listing'));
      await tester.pumpAndSettle();

      final create = sent.singleWhere((item) => item.method == 'POST');
      final start = sentTime(create, 'pickupStart');
      expect(
        DateTime(start.year, start.month, start.day),
        DateTime(2026, 11, 7),
      );
      expect(sentTime(create, 'pickupEnd').day, 7);
      expect(create.body!.containsKey('repeat'), isFalse);
    });

    testWidgets('late at night the form starts on Tomorrow', (tester) async {
      await pumpRouted(
        tester,
        fakeListingServer([], listingJson()),
        () => addListingPage(lateNight),
      );
      expect(shownPickupDay(tester), PickupDay.tomorrow);
      expect(find.text('12:00 AM'), findsOneWidget);
    });

    testWidgets('going back to Today with a time already passed says so', (
      tester,
    ) async {
      await pumpRouted(
        tester,
        fakeListingServer([], listingJson()),
        () => addListingPage(lateNight),
      );
      await tester.tap(find.text('Today'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          "That time has passed. Choose a time that hasn't passed yet.",
        ),
        findsOneWidget,
      );
    });
  });

  testWidgets('a tomorrow listing opens on Tomorrow with nothing to save', (
    tester,
  ) async {
    final json = listingJson(
      start: DateTime(2026, 11, 7, 17),
      end: DateTime(2026, 11, 7, 19),
    );
    await pumpRouted(
      tester,
      fakeListingServer([], json),
      () => AddListingPage(
        now: () => morning,
        editing: Listing.fromJson(json),
        timePicker: (context, initial) async => initial,
      ),
    );
    expect(shownPickupDay(tester), PickupDay.tomorrow);
    final save = find.widgetWithText(FilledButton, 'Save Changes');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
  });

  testWidgets('active orders lock the pickup day as well as the times', (
    tester,
  ) async {
    final json = listingJson(
      start: DateTime(2026, 11, 7, 17),
      end: DateTime(2026, 11, 7, 19),
    );
    await pumpRouted(
      tester,
      fakeListingServer([], json, activeOrders: 2),
      () => AddListingPage(
        now: () => morning,
        editing: Listing.fromJson(json),
        timePicker: (context, initial) async => initial,
      ),
    );
    final choice = tester.widget<SegmentedButton<PickupDay>>(
      find.byKey(const ValueKey('pickup-day')),
    );
    expect(choice.onSelectionChanged, isNull);
    expect(choice.selected.single, PickupDay.tomorrow);
  });

  group('Relist Item', () {
    testWidgets('an ended item can be relisted for tomorrow', (tester) async {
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
      await tester.tap(find.text('Tomorrow'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Relist Item'));
      await tester.pumpAndSettle();

      final relist = sent.singleWhere((item) => item.method == 'POST');
      expect(relist.path, '/api/listings/l1/relist');
      expect(sentTime(relist, 'pickupStart').day, 7);
      expect(sent.where((item) => item.method == 'PUT'), isEmpty);
    });
  });

  group('leaving with unsaved changes', () {
    testWidgets('Back after typing on Add a Listing asks first', (
      tester,
    ) async {
      final results = await pumpRouted(
        tester,
        fakeListingServer([], listingJson()),
        () => addListingPage(morning),
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Discard Changes?'), findsNothing);
      expect(results, [null]);

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.bySemanticsLabel('Item name'), 'Kuih');
      await tester.pump();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Discard Changes?'), findsOneWidget);
      await tester.tap(find.text('Keep Editing'));
      await tester.pumpAndSettle();
      expect(find.text('Kuih'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, 'Discard'));
      await tester.pumpAndSettle();
      expect(find.text('Open'), findsOneWidget);
    });

    testWidgets('Back after typing a stock on Relist Item asks first', (
      tester,
    ) async {
      final ended = Listing.fromJson(
        listingJson(
          start: DateTime(2026, 11, 6, 7),
          end: DateTime(2026, 11, 6, 9),
        ),
      );
      await pumpRouted(
        tester,
        fakeListingServer([], listingJson()),
        () => RelistPage(listing: ended, now: () => morning),
      );
      await tester.enterText(find.bySemanticsLabel('Stock'), '10');
      await tester.pump();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Discard Changes?'), findsOneWidget);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Discard'));
      await tester.pumpAndSettle();
      expect(find.text('Open'), findsOneWidget);
    });
  });

  testWidgets('saving an incomplete form scrolls to the first problem', (
    tester,
  ) async {
    await pumpRouted(
      tester,
      fakeListingServer([], listingJson()),
      () => addListingPage(morning),
      size: const Size(360, 700),
    );
    await tester.enterText(find.bySemanticsLabel('Item name'), 'Nasi Lemak');
    await tester.enterText(find.bySemanticsLabel('Original (RM)'), '8');
    await tester.scrollUntilVisible(
      find.text('Save Listing'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Save Listing'));
    await tester.pumpAndSettle();

    final error = tester.getRect(find.text('Choose a category.'));
    expect(error.top, greaterThan(0));
    expect(error.bottom, lessThan(700));
  });

  group('no overflow', () {
    for (final (width, scale) in [
      (320.0, 1.0),
      (360.0, 1.0),
      (360.0, 1.5),
      (360.0, 2.0),
      (411.0, 1.3),
      (411.0, 2.0),
    ]) {
      Widget app(Widget page) => Provider<ListingRepository>(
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
            child: page,
          ),
        ),
      );

      testWidgets('Relist Item at $width x$scale', (tester) async {
        tester.view.physicalSize = Size(width, 2400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final ended = Listing.fromJson(
          listingJson(
            start: DateTime(2026, 11, 6, 7),
            end: DateTime(2026, 11, 6, 9),
          ),
        );
        await tester.pumpWidget(
          app(RelistPage(listing: ended, now: () => morning)),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        // The photo never grows with the text.
        final photo = tester.getRect(
          find.byKey(const ValueKey('relist-photo')),
        );
        expect(photo.height, lessThanOrEqualTo(200));
        // Start and End sit side by side while a time fits each on one
        // line, otherwise (and always at large text) one under the other.
        final start = tester.getRect(find.text('Start'));
        final end = tester.getRect(find.text('End'));
        if (scale >= 1.5 || end.top != start.top) {
          expect(end.top, greaterThan(start.bottom));
        }
      });

      testWidgets('Add a Listing at $width x$scale', (tester) async {
        tester.view.physicalSize = Size(width, 2400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(app(AddListingPage(now: () => morning)));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });
}
