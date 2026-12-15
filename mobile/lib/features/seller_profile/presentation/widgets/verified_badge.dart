import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/verification.dart';
import 'verification_card.dart';

// A stall name with the green Verified seal right after its last word, so a
// long name wraps with the seal still beside it. Tapping the seal explains it.
class StallNameText extends StatelessWidget {
  const StallNameText(
    this.name, {
    super.key,
    required this.verified,
    this.style,
    this.textKey,
  });

  final String name;
  final bool verified;
  final TextStyle? style;
  final Key? textKey;

  @override
  Widget build(BuildContext context) {
    final resolved = DefaultTextStyle.of(context).style.merge(style);
    // The seal follows the text size, so it grows with large text too.
    final size = MediaQuery.textScalerOf(context)
        .scale((resolved.fontSize ?? 16) * 1.05);
    return Text.rich(
      key: textKey,
      TextSpan(
        text: name,
        children: [
          if (verified)
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsets.only(left: 6),
                child: VerifiedBadge(size: size),
              ),
            ),
        ],
      ),
      style: style,
    );
  }
}

// The tappable seal. Its tap area is at least 32 px, bigger than the seal.
class VerifiedBadge extends StatelessWidget {
  const VerifiedBadge({super.key, this.size = 18});

  final double size;

  static const minTapSize = 32.0;

  @override
  Widget build(BuildContext context) {
    final box = size < minTapSize ? minTapSize : size;
    return Semantics(
      button: true,
      label: VerificationText.customerTitle,
      excludeSemantics: true,
      child: InkResponse(
        key: const ValueKey('verified-badge'),
        radius: box / 2,
        onTap: () => showCustomerVerification(context),
        child: SizedBox.square(
          dimension: box,
          child: Center(child: VerifiedSeal(size: size)),
        ),
      ),
    );
  }
}

// What the badge means, for customers.
Future<void> showCustomerVerification(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) {
      final textTheme = Theme.of(context).textTheme;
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
            children: [
              Row(
                children: [
                  const VerifiedSeal(size: 28),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      VerificationText.customerTitle,
                      style: textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(VerificationText.customerBody, style: textTheme.bodyMedium),
              const SizedBox(height: AppSpacing.sm),
              Text(
                VerificationText.customerLimits,
                style: textTheme.bodyMedium?.copyWith(
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Got It'),
              ),
            ],
          ),
        ),
      );
    },
  );
}
