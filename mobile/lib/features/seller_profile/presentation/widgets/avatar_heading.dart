import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';

// A stall's picture with its name beside it, or above it at large text so
// the name gets the full width.
class AvatarHeading extends StatelessWidget {
  const AvatarHeading({super.key, required this.avatar, required this.child});

  final Widget avatar;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (LargeText.isLarge(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          avatar,
          const SizedBox(height: AppSpacing.sm),
          child,
        ],
      );
    }
    return Row(
      children: [
        avatar,
        const SizedBox(width: AppSpacing.md),
        Expanded(child: child),
      ],
    );
  }
}
