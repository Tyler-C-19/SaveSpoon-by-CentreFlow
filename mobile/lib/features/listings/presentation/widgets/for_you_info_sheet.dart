import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../profile/presentation/pages/food_prefs_page.dart'
    show PrivacyPolicyLink;

const String forYouCurated = 'Curated for you by SaveSpoon AI.';
const String forYouExplained =
    "It looks at what you've ordered and favourited, your food preferences, "
    'how soon pickup ends, the discount, how many are left, and how close the '
    'food is.';
const String forYouAiNote =
    "Only the names of food you've ordered or favourited are sent to SaveSpoon AI, "
    'and only when they change.';

// Says how For You picks food. Returns true when Edit Food Preferences was
// chosen.
Future<bool> showForYouInfo(
  BuildContext context, {
  required bool canEditPrefs,
}) async =>
    await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => ForYouInfoSheet(canEditPrefs: canEditPrefs),
    ) ==
    true;

class ForYouInfoSheet extends StatelessWidget {
  const ForYouInfoSheet({super.key, required this.canEditPrefs});

  final bool canEditPrefs;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: AppColors.textMuted,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.md,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Why These?',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          const _Curated(),
          const SizedBox(height: AppSpacing.sm),
          Text(forYouExplained, style: theme.textTheme.bodyMedium),
          const SizedBox(height: AppSpacing.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.lock_outline,
                  size: 16,
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(forYouAiNote, style: muted),
                    PrivacyPolicyLink(
                      linkKey: const ValueKey('for-you-privacy'),
                      style: muted,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (canEditPrefs) ...[
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton.icon(
              key: const ValueKey('for-you-edit-prefs'),
              onPressed: () => Navigator.of(context).pop(true),
              icon: const Icon(Icons.tune),
              label: const Text('Edit Food Preferences'),
            ),
          ],
        ],
      ),
    );
  }
}

// "SaveSpoon AI" in green with its sparkle, as on the For You heading.
class _Curated extends StatelessWidget {
  const _Curated();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium?.copyWith(
      fontWeight: FontWeight.w600,
    );
    final green = theme.colorScheme.primary;
    return Text.rich(
      key: const ValueKey('for-you-curated'),
      semanticsLabel: forYouCurated,
      TextSpan(
        style: style,
        children: [
          const TextSpan(text: 'Curated for you by '),
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.only(right: 2),
              child: Icon(Icons.auto_awesome, size: 16, color: green),
            ),
          ),
          TextSpan(
            text: 'SaveSpoon AI',
            style: TextStyle(color: green, fontWeight: FontWeight.w700),
          ),
          const TextSpan(text: '.'),
        ],
      ),
    );
  }
}
