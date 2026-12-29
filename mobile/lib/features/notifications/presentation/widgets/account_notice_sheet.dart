import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/utils/text_breaks.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../../core/widgets/sheet_heading.dart';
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

// A heading in Title Case, as "Account notice" becomes "Account Notice".
// Short joining words stay lower case after the first word.
String titleCase(String text) {
  const small = {
    'a',
    'an',
    'and',
    'as',
    'at',
    'by',
    'for',
    'in',
    'of',
    'on',
    'or',
    'the',
    'to',
  };
  final words = text.split(' ');
  return [
    for (var i = 0; i < words.length; i++)
      if (words[i].isEmpty || (i > 0 && small.contains(words[i])))
        words[i]
      else
        words[i][0].toUpperCase() + words[i].substring(1),
  ].join(' ');
}

class AccountNoticeSheet extends StatelessWidget {
  const AccountNoticeSheet({super.key, required this.notice});

  final AppNotification notice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final parts = accountNoticeParts(notice.body);
    final paragraphs = LargeText.isLarge(context)
        ? parts.rest.split(RegExp(r'\n\s*\n'))
        : [parts.rest];
    // The words scroll above Got It, which stays put.
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: ScrollEdgeFade(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  0,
                  AppSpacing.lg,
                  AppSpacing.md,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Good news, like a lifted suspension, has no reason. At
                    // large text the words get the picture's room.
                    if (parts.reason != null &&
                        !LargeText.isLarge(context)) ...[
                      Center(
                        child: CircleAvatar(
                          radius: 28,
                          backgroundColor: colors.errorContainer,
                          child: Icon(
                            Icons.gavel_rounded,
                            color: colors.onErrorContainer,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    Semantics(
                      header: true,
                      child: Text(
                        titleCase(notice.title),
                        textAlign: TextAlign.center,
                        style: HeadingStyles.sheet(context),
                      ),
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
                          // "no-shows" keeps its hyphen on one line.
                          'Reason: ${reason.replaceAll('-', '\u2011')}',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: colors.onErrorContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    // At large text the paragraphs sit closer, so the start of
                    // a hidden one shows instead of the blank line before it.
                    for (final (i, words) in paragraphs.indexed) ...[
                      if (i > 0) const SizedBox(height: AppSpacing.sm),
                      EmailText(
                        words,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              AppSpacing.lg,
            ),
            child: AppButton(
              label: 'Got It',
              onPressed: () => Navigator.pop(context),
            ),
          ),
        ],
      ),
    );
  }
}
