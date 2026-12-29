import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../../core/widgets/sheet_heading.dart';
import '../../../auth/presentation/widgets/terms_links.dart';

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
      isScrollControlled: true,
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
    final lockSize = LargeText.icon(context, 16);
    final lockLine = MediaQuery.textScalerOf(context)
        .scale((muted?.fontSize ?? 12) * (muted?.height ?? 1.33));
    // The words scroll when they don't fit; the button stays in view.
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHeading('Why These?'),
          Flexible(
            child: ScrollEdgeFade(
              child: SingleChildScrollView(
                key: const ValueKey('for-you-info-scroll'),
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  0,
                  AppSpacing.lg,
                  AppSpacing.sm,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _Curated(),
                    const SizedBox(height: AppSpacing.sm),
                    Text(forYouExplained, style: theme.textTheme.bodyMedium),
                    const SizedBox(height: AppSpacing.md),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          height: math.max(lockLine, lockSize),
                          child: Icon(
                            Icons.lock_outline,
                            size: lockSize,
                            color: AppColors.textMuted,
                          ),
                        ),
                        SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(forYouAiNote, style: muted),
                              _PrivacyLink(style: muted),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (canEditPrefs)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.xs,
                  AppSpacing.lg,
                  AppSpacing.md,
                ),
                child: OutlinedButton.icon(
                  key: const ValueKey('for-you-edit-prefs'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: () => Navigator.of(context).pop(true),
                  icon: LargeText.buttonLead(context, const Icon(Icons.tune)),
                  label: const Text('Edit Food Preferences', textAlign: TextAlign.center),
                ),
              ),
            )
          else
            const SizedBox(height: AppSpacing.md),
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
              child: Icon(
                Icons.auto_awesome,
                size: LargeText.buttonIcon(context, 16),
                color: green,
              ),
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

// "Read our Privacy Policy", where only "Privacy Policy" is the link. The
// link moves under the words when they don't fit on one line.
class _PrivacyLink extends StatelessWidget {
  const _PrivacyLink({this.style});

  final TextStyle? style;

  Future<void> _open(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    if (await openWebPage(privacyUri)) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text(websiteFailed)));
  }

  @override
  Widget build(BuildContext context) {
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('Read our ', style: style),
        TextButton(
          key: const ValueKey('for-you-privacy'),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            minimumSize: const Size(48, 48),
            tapTargetSize: MaterialTapTargetSize.padded,
            textStyle: style?.copyWith(fontWeight: FontWeight.w700),
          ),
          onPressed: () => _open(context),
          child: const Text('Privacy Policy', textAlign: TextAlign.center),
        ),
      ],
    );
  }
}
