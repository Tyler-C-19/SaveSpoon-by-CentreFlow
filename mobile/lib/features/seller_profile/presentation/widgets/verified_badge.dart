import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/first_line_icon.dart';
import '../../../../core/widgets/plain_words_tap.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../../core/widgets/sheet_heading.dart';
import '../../domain/verification.dart';
import 'verification_card.dart';

// A stall name with the green Verified seal right after its last word, one
// word-space away. The name keeps to [maxLines] lines; when it is cut short the
// "..." leaves room so the seal still sits on the last line. With large text
// the seal moves under the name with the word "Verified".
class StallNameText extends StatelessWidget {
  const StallNameText(
    this.name, {
    super.key,
    required this.verified,
    this.style,
    this.textKey,
    this.maxLines = 2,
  });

  final String name;
  final bool verified;
  final TextStyle? style;
  final Key? textKey;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final resolved = DefaultTextStyle.of(context).style.merge(style);
    if (!verified) {
      return Text(
        name,
        key: textKey,
        style: style,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
      );
    }
    final scaler = MediaQuery.textScalerOf(context);
    final base = (resolved.fontSize ?? 16) * 1.05;
    final size = math.min(scaler.scale(base), base * 1.3);
    if (LargeText.isLarge(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            name,
            key: textKey,
            style: style,
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: AppSpacing.xs),
          const VerifiedTag(),
        ],
      );
    }
    // Text.rich grows a widget inside it with the text, so the seal is drawn
    // at [size] by handing it a size divided by that growth.
    final fontSize = resolved.fontSize ?? 14;
    final growth = scaler.scale(fontSize) / fontSize;
    return LayoutBuilder(
      builder: (context, constraints) {
        final direction = Directionality.of(context);
        TextPainter paint(String text) => TextPainter(
          text: TextSpan(text: text, style: resolved),
          textDirection: direction,
          textScaler: scaler,
          maxLines: maxLines,
        )..layout(maxWidth: constraints.maxWidth);
        final gap = paint(' ').width;
        final width = constraints.maxWidth;
        // The text keeps to its lines with room for the seal on the last one.
        bool fits(String text) {
          final painter = paint(text);
          final over = painter.didExceedMaxLines;
          final lines = painter.computeLineMetrics();
          painter.dispose();
          if (over) return false;
          final last = lines.isEmpty ? 0.0 : lines.last.width;
          return last + gap + size <= width;
        }

        var shown = name;
        if (width.isFinite && !fits(name)) {
          // The last word moves down with the seal before anything is cut.
          final cut = name.trimRight().lastIndexOf(' ');
          final moved = cut <= 0
              ? null
              : '${name.substring(0, cut)}\n${name.substring(cut + 1).trim()}';
          if (moved != null && fits(moved)) {
            shown = moved;
          } else {
            var low = 0;
            var high = name.length;
            while (low < high) {
              final mid = (low + high + 1) ~/ 2;
              if (fits('${name.substring(0, mid).trimRight()}\u2026')) {
                low = mid;
              } else {
                high = mid - 1;
              }
            }
            shown = '${name.substring(0, low).trimRight()}\u2026';
          }
        }
        return Semantics(
          label: name,
          child: Text.rich(
            key: textKey,
            TextSpan(
              text: shown,
              semanticsLabel: '',
              children: [
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: VerifiedBadge(size: size / growth, gap: gap / growth),
                ),
              ],
            ),
            style: style,
            maxLines: maxLines,
          ),
        );
      },
    );
  }
}

// The seal with the word "Verified", for large text. Tapping it explains it.
class VerifiedTag extends StatelessWidget {
  const VerifiedTag({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: VerificationText.customerTitle,
      excludeSemantics: true,
      child: PlainWordsTap(
        key: const ValueKey('verified-badge'),
        onTap: () => showCustomerVerification(context),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              VerifiedSeal(size: LargeText.icon(context, 18)),
              SizedBox(width: LargeText.gap(context, AppSpacing.xs + 2)),
              Flexible(
                child: Text(
                  'Verified',
                  style: textTheme.labelLarge?.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// The tappable seal, one word-space after the name. The space before it is
// part of its tap area.
class VerifiedBadge extends StatelessWidget {
  const VerifiedBadge({super.key, this.size = 18, this.gap = 6});

  final double size;
  final double gap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: VerificationText.customerTitle,
      excludeSemantics: true,
      child: GestureDetector(
        key: const ValueKey('verified-badge'),
        behavior: HitTestBehavior.opaque,
        onTap: () => showCustomerVerification(context),
        child: Padding(
          padding: EdgeInsetsDirectional.only(start: gap),
          child: VerifiedSeal(size: size),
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
      final title = HeadingStyles.sheet(context);
      final line = FirstLineIcon.lineHeight(context, title);
      final seal = LargeText.icon(context, 28);
      // Got It stays pinned under the words, which scroll with a fade.
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: ScrollEdgeFade(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    0,
                    AppSpacing.lg,
                    AppSpacing.sm,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // The seal sits level with the heading's first line.
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            height: math.max(line, seal),
                            child: Center(child: VerifiedSeal(size: seal)),
                          ),
                          SizedBox(
                            width: LargeText.gap(context, AppSpacing.sm),
                          ),
                          Expanded(
                            child: SheetHeading(
                              VerificationText.customerTitle,
                              padding: EdgeInsets.zero,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        VerificationText.customerBody,
                        style: textTheme.bodyMedium,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        VerificationText.customerLimits,
                        style: textTheme.bodyMedium?.copyWith(
                          color: AppColors.textMuted,
                        ),
                      ),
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
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Got It', textAlign: TextAlign.center),
              ),
            ),
          ],
        ),
      );
    },
  );
}
