import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/routing/app_router.dart';
import 'package:savespoon/features/notifications/domain/app_notification.dart';
import 'package:savespoon/features/notifications/presentation/notification_links.dart';
import 'package:savespoon/features/seller_profile/data/vendor_repository.dart';
import 'package:savespoon/features/seller_profile/domain/vendor_profile.dart';
import 'package:savespoon/features/seller_profile/domain/verification.dart';
import 'package:savespoon/features/seller_profile/presentation/widgets/verification_card.dart';
import 'package:savespoon/features/seller_profile/presentation/widgets/verified_badge.dart';

// Android 14+ grows small text more than large text.
class _AndroidText extends TextScaler {
  const _AndroidText(this.top);

  final double top;

  @override
  double scale(double fontSize) {
    final fade = ((fontSize - 12) / 88).clamp(0.0, 1.0);
    return fontSize * (top + (1 - top) * fade);
  }

  @override
  double get textScaleFactor => top;
}

class _MemorySeenStore implements VerificationSeenStore {
  String? value;
  int writes = 0;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String next) async {
    value = next;
    writes++;
  }
}

const _widths = [320.0, 360.0, 411.0];
const _textScales = [1.0, 1.3, 2.0];
const _longReason =
    'The stall name matches another stall on campus. Use your own stall name '
    'so customers can tell the two apart when they collect their food.';

Widget _card(
  VerificationStatus status, {
  String? reason,
  String? reasonCode,
  String? changedAt,
  VerificationSeenStore? store,
  double width = 411,
  double scale = 1,
  bool reduceMotion = false,
  VoidCallback? onEdit,
  VoidCallback? onReverify,
}) {
  return Provider<VerificationSeenStore?>.value(
    value: store,
    child: MaterialApp(
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            size: Size(width, 800),
            textScaler: _AndroidText(scale),
            disableAnimations: reduceMotion,
          ),
          child: Scaffold(
            body: Center(
              child: SizedBox(
                width: width - 48,
                child: SingleChildScrollView(
                  child: VerificationCard(
                    status: status,
                    reason: reason,
                    reasonCode: reasonCode,
                    changedAt: changedAt,
                    onEdit: onEdit,
                    onReverify: onReverify,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

double _sealScale(WidgetTester tester) {
  final transform = tester.widget<Transform>(
    find.descendant(
      of: find.byType(VerifiedSeal),
      matching: find.byType(Transform),
    ),
  );
  return transform.transform.storage[0];
}

void main() {
  test(
    'the vendor profile reads its verification, and no status is waiting',
    () {
      Map<String, dynamic> json(Map<String, dynamic> extra) => {
        'stallName': 'Warung Pak Din',
        'location': {
          'coordinates': [103.6385, 1.559],
        },
        ...extra,
      };
      expect(
        VendorProfile.fromJson(json({})).verification,
        VerificationStatus.waiting,
      );
      final rejected = VendorProfile.fromJson(
        json({
          'verificationStatus': 'rejected',
          'verificationReason': 'Pickup pin is wrong',
          'verificationChangedAt': '2026-12-12T03:00:00.000Z',
        }),
      );
      expect(rejected.verification, VerificationStatus.rejected);
      expect(rejected.verificationReason, 'Pickup pin is wrong');
      expect(rejected.verificationChangedAt, '2026-12-12T03:00:00.000Z');
    },
  );

  test('a verification notification opens My Profile for vendors only', () {
    const link = NotificationLink(type: NotificationType.verification);
    expect(notificationLocation(link, 'vendor'), AppRoutes.vendorProfile);
    expect(notificationLocation(link, 'customer'), isNull);
    expect(
      NotificationType.from('verification'),
      NotificationType.verification,
    );
  });

  testWidgets('each status has its own icon and words', (tester) async {
    await tester.pumpWidget(_card(VerificationStatus.waiting));
    expect(find.text(VerificationText.waitingTitle), findsOneWidget);
    expect(find.byIcon(Icons.hourglass_top_rounded), findsOneWidget);
    expect(find.byType(VerifiedSeal), findsNothing);

    await tester.pumpWidget(
      _card(VerificationStatus.rejected, reason: 'Pickup pin is wrong'),
    );
    expect(find.text(VerificationText.rejectedTitle), findsOneWidget);
    expect(find.text('Reason: Pickup pin is wrong'), findsOneWidget);
    expect(find.byIcon(Icons.info_outline), findsOneWidget);

    await tester.pumpWidget(
      _card(
        VerificationStatus.verified,
        store: _MemorySeenStore()..value = 'verified:a',
        changedAt: 'a',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(VerificationText.verifiedTitle), findsOneWidget);
    expect(find.text(VerificationText.verifiedShort), findsOneWidget);
    // The full explanation waits behind "What does this mean?".
    expect(find.text(VerificationText.verifiedLimits), findsNothing);
    expect(find.byType(VerifiedSeal), findsOneWidget);
    final semantics = tester.ensureSemantics();
    expect(find.bySemanticsLabel(RegExp('Verified Stall')), findsWidgets);
    semantics.dispose();
  });

  testWidgets('What does this mean? opens the full explanation', (
    tester,
  ) async {
    await tester.pumpWidget(
      _card(
        VerificationStatus.verified,
        store: _MemorySeenStore()..value = 'verified:a',
        changedAt: 'a',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(VerificationText.moreLabel));
    await tester.pumpAndSettle();
    expect(find.text(VerificationText.verifiedBody), findsOneWidget);
    expect(find.text(VerificationText.verifiedLimits), findsOneWidget);
    expect(find.text(VerificationText.recheckNote), findsOneWidget);
    await tester.tap(find.text('Got It'));
    await tester.pumpAndSettle();
    expect(find.text(VerificationText.verifiedLimits), findsNothing);

    await tester.pumpWidget(
      _card(
        VerificationStatus.rejected,
        reason: 'Pickup pin is wrong',
        reasonCode: 'wrong_pin',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(VerificationText.moreLabel));
    await tester.pumpAndSettle();
    expect(find.text('Reason: Pickup pin is wrong'), findsNWidgets(2));
    expect(find.text(VerificationText.rejectedBody), findsOneWidget);
  });

  testWidgets('the seal plays once per verification', (tester) async {
    final store = _MemorySeenStore();
    await tester.pumpWidget(
      _card(
        VerificationStatus.verified,
        changedAt: '2026-12-12T03:00:00Z',
        store: store,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(_sealScale(tester), lessThan(0.9));
    await tester.pumpAndSettle();
    expect(_sealScale(tester), closeTo(1, 0.001));
    expect(store.value, 'verified:2026-12-12T03:00:00Z');

    // Opening My Profile again shows the seal still, with no animation.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      _card(
        VerificationStatus.verified,
        changedAt: '2026-12-12T03:00:00Z',
        store: store,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(_sealScale(tester), closeTo(1, 0.001));
    expect(store.writes, 1);

    // A later verification (after losing the badge) plays again.
    await tester.pumpWidget(
      _card(
        VerificationStatus.verified,
        changedAt: '2026-12-20T03:00:00Z',
        store: store,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(_sealScale(tester), lessThan(0.9));
    await tester.pumpAndSettle();
    expect(store.writes, 2);
  });

  testWidgets('with animations turned off the seal fades in smoothly', (
    tester,
  ) async {
    await tester.pumpWidget(
      _card(
        VerificationStatus.verified,
        changedAt: 'x',
        store: _MemorySeenStore(),
        reduceMotion: true,
      ),
    );
    await tester.pump();
    double opacity() => tester
        .widget<Opacity>(
          find.descendant(
            of: find.byType(VerifiedSeal),
            matching: find.byType(Opacity),
          ),
        )
        .opacity;
    await tester.pump(const Duration(milliseconds: 100));
    final early = opacity();
    expect(early, greaterThan(0));
    expect(early, lessThan(1));
    await tester.pump(const Duration(milliseconds: 150));
    expect(opacity(), greaterThan(early));
    await tester.pumpAndSettle();
    expect(opacity(), 1);
    expect(
      find.descendant(
        of: find.byType(VerifiedSeal),
        matching: find.byType(Transform),
      ),
      findsNothing,
    );
  });

  testWidgets('no storage on the phone still shows the seal', (tester) async {
    await tester.pumpWidget(_card(VerificationStatus.verified, changedAt: 'x'));
    await tester.pumpAndSettle();
    expect(find.byType(VerifiedSeal), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the card fits phone widths at large text sizes', (tester) async {
    for (final status in VerificationStatus.values) {
      for (final width in _widths) {
        for (final scale in _textScales) {
          await tester.pumpWidget(
            _card(
              status,
              reason: _longReason,
              changedAt: 'x',
              store: _MemorySeenStore()..value = 'verified:x',
              width: width,
              scale: scale,
            ),
          );
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: '$status at $width x $scale',
          );
          // The explanation sheet fits too.
          await tester.tap(find.text(VerificationText.moreLabel));
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: '$status sheet at $width x $scale',
          );
        }
      }
    }
  });

  testWidgets(
    'Not Verified keeps Edit Details and Re-verify in its explanation',
    (tester) async {
      var edits = 0;
      var asks = 0;
      await tester.pumpWidget(
        _card(
          VerificationStatus.rejected,
          reason: "Contact number doesn't work",
          reasonCode: 'phone_not_working',
          onEdit: () => edits++,
          onReverify: () => asks++,
        ),
      );
      await tester.pumpAndSettle();
      expect(VerificationText.rejectedTitle, 'Not Verified');
      expect(find.text(VerificationText.rejectedShort), findsOneWidget);
      // The card stays short: the actions are in the sheet.
      expect(find.text(VerificationText.editLabel), findsNothing);

      await tester.tap(find.text(VerificationText.moreLabel));
      await tester.pumpAndSettle();
      expect(find.text(VerificationText.rejectedBody), findsOneWidget);
      await tester.tap(find.text(VerificationText.editLabel));
      await tester.pumpAndSettle();
      expect(edits, 1);
      expect(find.text(VerificationText.rejectedBody), findsNothing);

      await tester.tap(find.text(VerificationText.moreLabel));
      await tester.pumpAndSettle();
      await tester.tap(find.text(VerificationText.reverifyLabel));
      await tester.pumpAndSettle();
      expect(asks, 1);

      // Waiting and verified stalls have nothing to fix.
      await tester.pumpWidget(
        _card(VerificationStatus.waiting, onEdit: () {}, onReverify: () {}),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(VerificationText.moreLabel));
      await tester.pumpAndSettle();
      expect(find.text(VerificationText.editLabel), findsNothing);
      expect(find.text(VerificationText.reverifyLabel), findsNothing);
    },
  );

  testWidgets('a reason editing cannot fix offers only Re-verify', (
    tester,
  ) async {
    for (final code in ['not_campus_vendor', 'other']) {
      await tester.pumpWidget(
        _card(
          VerificationStatus.rejected,
          reason: 'Not a campus food vendor',
          reasonCode: code,
          onEdit: () {},
          onReverify: () {},
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(VerificationText.mistakeShort), findsOneWidget);
      expect(find.text(VerificationText.rejectedShort), findsNothing);
      await tester.tap(find.text(VerificationText.moreLabel));
      await tester.pumpAndSettle();
      expect(find.text(VerificationText.mistakeBody), findsOneWidget);
      expect(find.text(VerificationText.editLabel), findsNothing);
      expect(find.text(VerificationText.reverifyLabel), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    }
    expect(canFixByEditing('wrong_pin'), isTrue);
    expect(canFixByEditing('not_campus_vendor'), isFalse);
    expect(canFixByEditing(null), isFalse);
  });

  testWidgets('the review note says the badge is removed for a while', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: BadgeReviewNote())),
    );
    expect(find.text(VerificationText.reviewNote), findsOneWidget);
    expect(VerificationText.reviewNote, contains('for a while'));
  });

  testWidgets('verified stalls show a tappable badge after the name', (
    tester,
  ) async {
    Widget name(bool verified, {double width = 411, double scale = 1}) =>
        MaterialApp(
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: _AndroidText(scale)),
              child: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: width - 48,
                    child: Row(
                      children: [
                        const SizedBox.square(dimension: 64),
                        Expanded(
                          child: StallNameText(
                            'Warung Nasi Campur Pak Din Yang Sangat Terkenal',
                            verified: verified,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

    await tester.pumpWidget(name(false));
    expect(find.byType(VerifiedBadge), findsNothing);

    await tester.pumpWidget(name(true));
    expect(find.byType(VerifiedBadge), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('verified-badge')));
    await tester.pumpAndSettle();
    expect(find.text(VerificationText.customerBody), findsOneWidget);
    expect(find.text(VerificationText.customerLimits), findsOneWidget);
    await tester.tap(find.text('Got It'));
    await tester.pumpAndSettle();

    for (final width in _widths) {
      for (final scale in _textScales) {
        await tester.pumpWidget(name(true, width: width, scale: scale));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$width x $scale');
        expect(
          find.byKey(const ValueKey('verified-badge')),
          findsOneWidget,
          reason: '$width x $scale',
        );
      }
    }
  });

  testWidgets('the hourglass and info icons ease in', (tester) async {
    await tester.pumpWidget(_card(VerificationStatus.rejected));
    double opacity() => tester
        .widget<Opacity>(
          find.descendant(
            of: find.byType(StatusIcon),
            matching: find.byType(Opacity),
          ),
        )
        .opacity;
    expect(opacity(), 0);
    await tester.pump(const Duration(milliseconds: 150));
    expect(opacity(), greaterThan(0));
    expect(opacity(), lessThan(1));
    await tester.pumpAndSettle();
    expect(opacity(), 1);
  });

  testWidgets('Confirm Change warns before a verified stall loses its badge', (
    tester,
  ) async {
    bool? answer;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => answer = await confirmBadgeChange(context),
            child: const Text('Save'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text(VerificationText.badgeChangeTitle), findsOneWidget);
    expect(find.text(VerificationText.badgeChangeBody), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(answer, isFalse);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final save = tester.widget<ButtonStyleButton>(
      find.ancestor(
        of: find.text('Save Changes'),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      ),
    );
    expect(
      save.style?.backgroundColor?.resolve({}),
      Theme.of(tester.element(find.text('Save Changes'))).colorScheme.error,
    );
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();
    expect(answer, isTrue);
  });

  test('Re-verify sends an empty object, which the server accepts', () async {
    late http.Request sent;
    final api = ApiClient(
      client: MockClient((request) async {
        sent = request;
        return http.Response(jsonEncode({'vendor': {}}), 200);
      }),
      baseUrl: 'http://test.local',
    );
    await VendorRepository(api).requestReverify();
    expect(sent.method, 'POST');
    expect(sent.url.path, '/api/vendors/me/reverify');
    // A body of "null" is refused by the server's JSON reader.
    expect(sent.body, '{}');
  });

  test('Re-verify asks once, then waits for the decision', () {
    expect(VerificationText.reverifyBody, contains('once'));
    expect(VerificationText.reverifyBody, isNot(contains('a day')));
    expect(VerificationText.rejectedBody, isNot(contains('a day')));
    expect(VerificationText.mistakeBody, isNot(contains('a day')));
  });

  testWidgets('the card eases in each time it appears, in every status', (
    tester,
  ) async {
    for (final status in VerificationStatus.values) {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        _card(
          status,
          changedAt: 'x',
          store: _MemorySeenStore()..value = 'verified:x',
        ),
      );
      double opacity() => tester
          .widget<Opacity>(
            find
                .descendant(
                  of: find.byType(CardEntrance),
                  matching: find.byType(Opacity),
                )
                .first,
          )
          .opacity;
      expect(opacity(), 0, reason: '$status');
      // The fade starts once the first frame has been drawn.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(opacity(), greaterThan(0));
      expect(opacity(), lessThan(1));
      await tester.pumpAndSettle();
      expect(opacity(), 1);
    }
  });

  testWidgets('a slow first frame does not use up the fade', (tester) async {
    var done = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: CardEntrance(onDone: () => done++, child: const Text('Card')),
      ),
    );
    double opacity() => tester
        .widget<Opacity>(
          find
              .descendant(
                of: find.byType(CardEntrance),
                matching: find.byType(Opacity),
              )
              .first,
        )
        .opacity;
    // On the phone the frame that builds the card can take 300 ms or more.
    await tester.pump(const Duration(milliseconds: 500));
    expect(opacity(), 0);
    await tester.pump(const Duration(milliseconds: 120));
    expect(opacity(), greaterThan(0));
    expect(opacity(), lessThan(1));
    expect(done, 0);
    await tester.pumpAndSettle();
    expect(opacity(), 1);
    expect(done, 1);
  });

  testWidgets('Re-verify waits until the sheet has slid away', (tester) async {
    var asks = 0;
    await tester.pumpWidget(
      _card(
        VerificationStatus.rejected,
        reason: 'Stall details incomplete',
        reasonCode: 'details_incomplete',
        onEdit: () {},
        onReverify: () => asks++,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(VerificationText.moreLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text(VerificationText.reverifyLabel));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // Still closing: the question isn't asked over a moving sheet.
    expect(asks, 0);
    await tester.pumpAndSettle();
    expect(asks, 1);
    expect(find.text(VerificationText.reverifyLabel), findsNothing);
  });

  testWidgets('a new status fades in over the old one', (tester) async {
    await tester.pumpWidget(
      _card(VerificationStatus.rejected, reason: 'Stall details incomplete'),
    );
    await tester.pumpAndSettle();
    await tester.pumpWidget(_card(VerificationStatus.waiting));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    // Both show, blending, so the spot never goes empty.
    expect(find.text(VerificationText.rejectedTitle), findsOneWidget);
    expect(find.text(VerificationText.waitingTitle), findsOneWidget);
    double opacityOf(String title) => tester
        .widget<Opacity>(
          find
              .ancestor(of: find.text(title), matching: find.byType(Opacity))
              .first,
        )
        .opacity;
    expect(opacityOf(VerificationText.rejectedTitle), inExclusiveRange(0, 1));
    expect(opacityOf(VerificationText.waitingTitle), inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(find.text(VerificationText.rejectedTitle), findsNothing);
    expect(find.text(VerificationText.waitingTitle), findsOneWidget);
  });

  testWidgets('the card blends out of the placeholder without rising', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: CardEntrance(
          from: VerificationCardPlaceholder(),
          child: Text('Card', key: ValueKey('card')),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final placeholder = tester.widget<Opacity>(
      find
          .ancestor(
            of: find.byType(VerificationCardPlaceholder),
            matching: find.byType(Opacity),
          )
          .first,
    );
    final card = tester.widget<Opacity>(
      find
          .ancestor(of: find.text('Card'), matching: find.byType(Opacity))
          .first,
    );
    expect(placeholder.opacity, closeTo(1 - card.opacity, 0.001));
    expect(card.opacity, inExclusiveRange(0, 1));
    final shift = tester.widget<Transform>(
      find
          .ancestor(of: find.text('Card'), matching: find.byType(Transform))
          .first,
    );
    expect(shift.transform.getTranslation().y, 0);
    await tester.pumpAndSettle();
    expect(find.byType(VerificationCardPlaceholder), findsNothing);
  });

  testWidgets('an open explanation follows a decision made meanwhile', (
    tester,
  ) async {
    final store = _MemorySeenStore()..value = 'verified:b';
    await tester.pumpWidget(
      _card(
        VerificationStatus.rejected,
        reason: 'Stall details incomplete',
        reasonCode: 'incomplete_details',
        store: store,
        onEdit: () {},
        onReverify: () {},
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(VerificationText.moreLabel));
    await tester.pumpAndSettle();
    expect(find.text(VerificationText.reverifyLabel), findsOneWidget);

    // An admin verifies the stall while the sheet is open.
    await tester.pumpWidget(
      _card(
        VerificationStatus.verified,
        changedAt: 'b',
        store: store,
        onEdit: () {},
        onReverify: () {},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(VerificationText.verifiedBody), findsOneWidget);
    expect(find.text(VerificationText.reverifyLabel), findsNothing);
    expect(find.text('Got It'), findsOneWidget);
  });
}
