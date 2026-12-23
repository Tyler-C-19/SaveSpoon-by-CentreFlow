import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_button.dart';
import '../../domain/app_notification.dart';

// An account notice reads "Reason: <reason>. <the rest>". The reason goes in
// the red box.
({String? reason, String rest}) accountNoticeParts(String body) {
  final match = RegExp(
    r'^Reason: (.+?)\.\s+(.*)$',
    dotAll: true,
  ).firstMatch(body.trim());
  if (match == null) return (reason: null, rest: body);
  return (reason: match.group(1), rest: match.group(2)!);
}

// The details of an account notice, such as a suspension waiting for the
// account's current orders.
Future<void> showAccountNoticeSheet(
  BuildContext context,
  AppNotification notice,
) => showModalBottomSheet<void>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => AccountNoticeSheet(notice: notice),
);

class AccountNoticeSheet extends StatelessWidget {
  const AccountNoticeSheet({super.key, required this.notice});

  final AppNotification notice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final parts = accountNoticeParts(notice.body);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          0,
          AppSpacing.lg,
          AppSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: CircleAvatar(
                radius: 28,
                backgroundColor: colors.errorContainer,
                child: Icon(Icons.gavel, color: colors.onErrorContainer),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              notice.title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: AppSpacing.md),
            if (parts.reason case final reason?)
              Container(
                key: const ValueKey('account-notice-reason'),
                margin: const EdgeInsets.only(bottom: AppSpacing.md),
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: colors.errorContainer,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Text(
                  'Reason: $reason',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: colors.onErrorContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            Text(
              parts.rest,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppColors.textMuted,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            AppButton(label: 'OK', onPressed: () => Navigator.pop(context)),
          ],
        ),
      ),
    );
  }
}
