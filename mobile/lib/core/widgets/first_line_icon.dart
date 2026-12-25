import 'package:flutter/material.dart';

import '../utils/large_text.dart';

// An icon that grows with the text and sits level with the first line of the
// text beside it, however many lines that text wraps to.
class FirstLineIcon extends StatelessWidget {
  const FirstLineIcon(
    this.icon, {
    super.key,
    this.size = 20,
    this.color,
    this.style,
  });

  final IconData icon;
  final double size;
  final Color? color;
  // The style of the text the icon sits beside.
  final TextStyle? style;

  static double lineHeight(BuildContext context, TextStyle? style) {
    final resolved = DefaultTextStyle.of(context).style.merge(style);
    final painter = TextPainter(
      text: TextSpan(text: 'Ag', style: resolved),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final height = painter.height;
    painter.dispose();
    return height;
  }

  @override
  Widget build(BuildContext context) {
    final iconSize = LargeText.icon(context, size);
    final line = lineHeight(context, style);
    // An icon taller than the line spills a little above and below it, so
    // its centre stays on the line's centre.
    return SizedBox(
      width: iconSize,
      height: line,
      child: OverflowBox(
        maxHeight: iconSize > line ? iconSize : line,
        child: Icon(icon, size: iconSize, color: color),
      ),
    );
  }
}

// An icon beside a title and the line under it, in the middle of the two.
// When the words run on, it stays beside the first two lines.
class TwoLineIcon extends StatelessWidget {
  const TwoLineIcon(
    this.icon, {
    super.key,
    this.size = 20,
    this.color,
    this.titleStyle,
    this.lineStyle,
  });

  final IconData icon;
  final double size;
  final Color? color;
  final TextStyle? titleStyle;
  final TextStyle? lineStyle;

  static double heightOf(
    BuildContext context,
    TextStyle? titleStyle,
    TextStyle? lineStyle,
  ) =>
      FirstLineIcon.lineHeight(context, titleStyle) +
      FirstLineIcon.lineHeight(context, lineStyle);

  @override
  Widget build(BuildContext context) {
    final iconSize = LargeText.icon(context, size);
    return SizedBox(
      width: iconSize,
      height: heightOf(context, titleStyle, lineStyle),
      child: Center(
        child: Icon(icon, size: iconSize, color: color),
      ),
    );
  }
}
