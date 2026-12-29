import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/core/utils/text_breaks.dart';
import 'package:savespoon/core/widgets/scroll_edge_fade.dart';
import 'package:savespoon/features/notifications/domain/app_notification.dart';
import 'package:savespoon/features/notifications/presentation/widgets/account_notice_sheet.dart';
import 'package:savespoon/features/profile/presentation/widgets/profile_text_field.dart';

const _sizes = [
  (320.0, 1.0),
  (360.0, 1.0),
  (360.0, 1.5),
  (360.0, 2.0),
  (384.0, 1.3),
  (411.0, 1.3),
  (411.0, 2.0),
];

Future<void> _pump(
  WidgetTester tester,
  Widget Function(BuildContext context) page, {
  required double width,
  required double scale,
}) async {
  tester.view.physicalSize = Size(width, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Builder(builder: page),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final (width, scale) in _sizes) {
    final size = '$width x$scale';

    testWidgets('typing in an email field keeps its break points at $size', (
      tester,
    ) async {
      final email = TextEditingController();
      addTearDown(email.dispose);
      await _pump(
        tester,
        (context) => Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: ProfileTextField(
              label: 'Email',
              controller: email,
              email: true,
            ),
          ),
        ),
        width: width,
        scale: scale,
      );
      await tester.enterText(find.byType(TextField), 'pak.din@uta.my');
      await tester.pump();
      expect(email.text, breakableEmail('pak.din@uta.my'));
      expect(plainEmail(email.text), 'pak.din@uta.my');
    });

    testWidgets('an account notice keeps Got It in view at $size', (
      tester,
    ) async {
      await _pump(
        tester,
        (context) => Scaffold(
          body: AccountNoticeSheet(
            notice: AppNotification(
              id: 'n1',
              type: NotificationType.accountNotice,
              title: 'Your Account Will Be Suspended',
              body:
                  'Reason: Repeated no-shows at pickup. '
                  '${'Your account stays open until your current orders are '
                          'collected. ' * 8}',
              createdAt: DateTime(2026, 11, 20, 12),
            ),
          ),
        ),
        width: width,
        scale: scale,
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(ScrollEdgeFade), findsOneWidget);
      final gotIt = tester.getRect(find.text('Got It'));
      expect(gotIt.bottom, lessThanOrEqualTo(640));
    });
  }
}
