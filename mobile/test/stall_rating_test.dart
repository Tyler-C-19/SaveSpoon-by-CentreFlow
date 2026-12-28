import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/features/seller_profile/domain/vendor_info.dart';
import 'package:savespoon/features/seller_profile/presentation/widgets/stall_rating.dart';
import 'package:savespoon/features/seller_profile/presentation/widgets/vendor_details_card.dart';

void main() {
  group('stall rating', () {
    test('shows the average only from 3 ratings', () {
      expect(stallRatingText(null, 0), 'No ratings yet');
      expect(stallRatingText(5, 1), 'New · 1 rating');
      expect(stallRatingText(4.5, 2), 'New · 2 ratings');
      expect(stallRatingText(4.56, 12), '4.6 · 12 ratings');
      expect(stallRatingText(4.6, 12840), '4.6 · 12,840 ratings');
      expect(groupDigits(1234567), '1,234,567');
      expect(groupDigits(999), '999');
      expect(stallRatingLabel(4.6, 12), 'Rated 4.6 out of 5 from 12 ratings');
      expect(stallRatingLabel(null, 0), 'No ratings yet');
    });

    test('stall info reads the average and count', () {
      final info = VendorInfo.fromJson({
        'vendor': {
          'stallName': 'Warung Pak Din',
          'ratingAverage': 4.6,
          'ratingCount': 12,
        },
      });
      expect(info.ratingAverage, 4.6);
      expect(info.ratingCount, 12);
      final none = VendorInfo.fromJson({
        'vendor': {'stallName': 'Kafe Cendana'},
      });
      expect(none.ratingAverage, isNull);
      expect(none.ratingCount, 0);
    });

    testWidgets('the line is muted until there is an average', (tester) async {
      Future<Icon> line(double? average, int count) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StallRatingLine(average: average, count: count),
            ),
          ),
        );
        return tester.widget<Icon>(find.byType(Icon));
      }

      expect((await line(4.6, 12)).color, ratingStarColor);
      expect(find.textContaining('4.6 · 12 ratings'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Rated 4.6 out of 5 from 12 ratings'),
        findsOneWidget,
      );
      expect((await line(null, 0)).icon, Icons.star_outline_rounded);
      expect(find.textContaining('No ratings yet'), findsOneWidget);
      expect((await line(5, 2)).icon, Icons.star_outline_rounded);
      expect(find.textContaining('New · 2 ratings'), findsOneWidget);
    });

    testWidgets('Food Details shows the stall\'s rating under its name', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: VendorDetailsCard(
              stallName: 'Warung Pak Din',
              onTap: () {},
              info: const VendorInfo(
                stallName: 'Warung Pak Din',
                ratingAverage: 2.7,
                ratingCount: 3,
              ),
            ),
          ),
        ),
      );
      expect(
        find.byKey(const ValueKey('food-details-stall-rating')),
        findsOneWidget,
      );
      expect(find.textContaining('2.7 · 3 ratings'), findsOneWidget);
    });

    testWidgets('the star is centred on the rating text', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(
            body: Center(child: StallRatingLine(average: 2.7, count: 3)),
          ),
        ),
      );
      final star = tester.getRect(find.byIcon(Icons.star_rounded));
      final line = tester.getRect(find.byType(StallRatingLine));
      expect((star.center.dy - line.center.dy).abs(), lessThan(2));
    });

    testWidgets('a new average cross-fades; the star stays still', (
      tester,
    ) async {
      Future<void> show(double average, int count) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StallRatingLine(average: average, count: count),
          ),
        ),
      );
      await show(3.7, 31);
      final star = tester.getRect(find.byIcon(Icons.star_rounded));

      await show(3.8, 32);
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.textContaining('3.7 · 31 ratings'), findsOneWidget);
      expect(find.textContaining('3.8 · 32 ratings'), findsOneWidget);
      expect(tester.getRect(find.byIcon(Icons.star_rounded)), star);

      await tester.pumpAndSettle();
      expect(find.textContaining('3.7 · 31 ratings'), findsNothing);
      expect(find.textContaining('3.8 · 32 ratings'), findsOneWidget);
    });

    testWidgets('a long average never squeezes the star out', (tester) async {
      tester.view.physicalSize = const Size(120, 400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: StallRatingLine(average: 4.6, count: 12345)),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byIcon(Icons.star_rounded), findsOneWidget);
    });
  });
}
