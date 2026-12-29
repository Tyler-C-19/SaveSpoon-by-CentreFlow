import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/first_line_icon.dart';

// Same title style as My Cart and Search.
class ProfileHeading extends StatelessWidget {
  const ProfileHeading({super.key, required this.title, this.caption});

  final String title;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        if (caption != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            caption!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppColors.textMuted,
            ),
          ),
        ],
      ],
    );
  }
}

// A pushed page's line under its app-bar title, saying what the page is for.
class PageCaption extends StatelessWidget {
  const PageCaption(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: AppColors.textMuted),
  );
}

// A card's title beside its pencil: the first line sits level with the
// pencil however many lines the title wraps to, with room under the last.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.titleMedium;
    final line = FirstLineIcon.lineHeight(context, style);
    // The pencil's own padding, and its icon, which grows with the text.
    final pencil = math.max(48.0, LargeText.icon(context, 24) + 16);
    return Padding(
      padding: EdgeInsets.only(
        top: math.max(0, (pencil - line) / 2),
        bottom: math.max(AppSpacing.xs, (pencil - line) / 2),
      ),
      child: Text(title, style: style),
    );
  }
}
