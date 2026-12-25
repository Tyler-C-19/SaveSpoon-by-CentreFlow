import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

// The one heading style for bottom sheets and dialogs.
abstract final class HeadingStyles {
  static TextStyle? sheet(BuildContext context) =>
      Theme.of(context).textTheme.titleLarge
          ?.copyWith(fontWeight: FontWeight.w700);

  static const EdgeInsets sheetPadding = EdgeInsets.fromLTRB(
    AppSpacing.lg,
    0,
    AppSpacing.sm,
    AppSpacing.sm,
  );
}

// A sheet's title, left-aligned.
class SheetHeading extends StatelessWidget {
  const SheetHeading(
    this.title, {
    super.key,
    this.subtitle,
    this.leading,
    this.padding = HeadingStyles.sheetPadding,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: padding.add(const EdgeInsets.only(right: AppSpacing.md)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (leading != null) ...[
            leading!,
            const SizedBox(width: AppSpacing.sm),
          ],
          Expanded(
            child: Semantics(
              header: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, style: HeadingStyles.sheet(context)),
                  if (subtitle != null)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.xs),
                      child: Text(
                        subtitle!,
                        style: textTheme.bodyMedium?.copyWith(
                          color: AppColors.textMuted,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
