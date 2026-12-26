import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/large_text.dart';

enum InfoTone { neutral, warning, success, danger }

// A tinted note with an icon: the same padding on every side, the icon level
// with the first line of text.
class InfoBox extends StatelessWidget {
  const InfoBox({
    super.key,
    required this.child,
    this.icon = Icons.info_outline_rounded,
    this.tone = InfoTone.neutral,
    this.action,
    this.bottomPadding = padding,
    this.textAction = false,
    this.textStyle,
  });

  InfoBox.text(
    String text, {
    Key? key,
    IconData icon = Icons.info_outline_rounded,
    InfoTone tone = InfoTone.neutral,
    Widget? action,
  }) : this(
         key: key,
         icon: icon,
         tone: tone,
         action: action,
         child: Text(text),
       );

  static const double padding = AppSpacing.md - 2;

  final Widget child;
  final IconData? icon;
  final InfoTone tone;
  final Widget? action;
  // Less when the last line is a button, whose tap area already adds room.
  final double bottomPadding;
  // The action is a text button: its words keep the box's own padding, as the
  // spare room in its tap area is counted.
  final bool textAction;
  // The words' style when smaller than the body text, so the icon stays level.
  final TextStyle? textStyle;

  static const double _buttonSide = 12;

  @override
  Widget build(BuildContext context) {
    final (background, foreground, border) = switch (tone) {
      InfoTone.neutral => (
        AppColors.field,
        AppColors.textMuted,
        AppColors.field,
      ),
      InfoTone.warning => (
        AppColors.warningPale,
        AppColors.onWarning,
        AppColors.endingSoonPale,
      ),
      InfoTone.success => (
        AppColors.primaryPale,
        AppColors.primary,
        AppColors.primarySoft,
      ),
      InfoTone.danger => (
        AppColors.lowStockPale,
        AppColors.lowStock,
        AppColors.lowStockPale,
      ),
    };
    final style = DefaultTextStyle.of(context).style
        .merge(textStyle ?? Theme.of(context).textTheme.bodyMedium);
    final lineHeight = MediaQuery.textScalerOf(context)
        .scale((style.fontSize ?? 14) * (style.height ?? 1.43));
    final iconSize = LargeText.icon(context, 20);
    final iconDrop = icon == null
        ? 0.0
        : math.max(0, iconSize - lineHeight) / 2;
    final label = MediaQuery.textScalerOf(context)
        .scale((Theme.of(context).textTheme.labelLarge?.fontSize ?? 14) * 1.2);
    final spare = math.max(0, 48 - label) / 2;
    final bottom = textAction && action != null
        ? math.max(0.0, padding - spare)
        : bottomPadding;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: border),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(0, padding, 0, bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: padding),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (icon != null) ...[
                    SizedBox(
                      height: lineHeight > iconSize ? lineHeight : iconSize,
                      child: Icon(icon, size: iconSize, color: foreground),
                    ),
                    SizedBox(width: LargeText.gap(context, AppSpacing.sm + 2)),
                  ],
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: iconDrop),
                      child: DefaultTextStyle.merge(
                        style: style.copyWith(
                          color: tone == InfoTone.neutral ? null : foreground,
                        ),
                        child: child,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (action != null) ...[
              if (!textAction) const SizedBox(height: AppSpacing.sm),
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: textAction ? padding - _buttonSide : padding,
                ),
                child: action!,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
