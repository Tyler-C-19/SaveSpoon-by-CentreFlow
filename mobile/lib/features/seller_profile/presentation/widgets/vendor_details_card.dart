import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/first_line_icon.dart';
import '../../../profile/presentation/widgets/profile_avatar.dart';
import '../../domain/vendor_info.dart';
import 'stall_rating.dart';
import 'verified_badge.dart';

// The stall on Food Details with its pickup and contact rows. Tapping the
// stall opens the stall's pane; the picture fills in once the vendor info
// arrives.
class VendorDetailsCard extends StatelessWidget {
  const VendorDetailsCard({
    super.key,
    required this.stallName,
    required this.onTap,
    this.info,
    this.details = const [],
  });

  final String stallName;
  final VendorInfo? info;
  final VoidCallback onTap;
  // Rows under the stall, such as the pickup address and contact number.
  final List<Widget> details;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final headingStyle = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.w700,
    );
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FirstLineIcon(
                Icons.info_outline,
                size: 22,
                color: colors.primary,
                style: headingStyle,
              ),
              SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
              Expanded(child: Text('Stall Details', style: headingStyle)),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          InkWell(
            key: const ValueKey('vendor-details-card'),
            borderRadius: BorderRadius.circular(AppRadius.md),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Row(
                children: [
                  ProfileAvatar(
                    name: stallName,
                    photoUrl: info?.photoUrl,
                    size: 44 * LargeText.iconScale(context, cap: 1.5),
                  ),
                  SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        StallNameText(
                          stallName,
                          verified: info?.verified ?? false,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        // Space kept while loading, so the rating fades in
                        // without moving anything.
                        AnimatedOpacity(
                          opacity: info == null ? 0 : 1,
                          duration: const Duration(milliseconds: 200),
                          child: StallRatingLine(
                            key: const ValueKey('food-details-stall-rating'),
                            average: info?.ratingAverage,
                            count: info?.ratingCount ?? 0,
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: AppColors.textMuted),
                ],
              ),
            ),
          ),
          if (details.isNotEmpty) ...[
            const Divider(height: AppSpacing.lg),
            ...details,
          ],
        ],
      ),
    );
  }
}
