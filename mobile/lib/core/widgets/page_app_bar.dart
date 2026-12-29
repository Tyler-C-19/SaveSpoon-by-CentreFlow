import 'dart:math' as math;

import 'package:flutter/material.dart';

// A pushed page's app bar whose title is never cut: it wraps onto more lines
// (the bar grows to fit them), and a word too wide for the line is drawn
// a little smaller rather than split.
AppBar pageAppBar(
  BuildContext context, {
  required String title,
  Widget? leading,
  List<Widget>? actions,
  Key? titleKey,
}) {
  final theme = Theme.of(context);
  final style = (theme.appBarTheme.titleTextStyle ?? theme.textTheme.titleLarge)
      ?.copyWith(color: theme.colorScheme.onSurface);
  // AppBar never draws its title larger than this.
  final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.34);
  final direction = Directionality.of(context);
  final canPop = ModalRoute.of(context)?.impliesAppBarDismissal ?? false;
  final leadingWidth = leading != null || canPop ? kToolbarHeight : 0.0;
  final room = math.max(
    48.0,
    MediaQuery.sizeOf(context).width -
        leadingWidth -
        NavigationToolbar.kMiddleSpacing * 2 -
        (actions?.length ?? 0) * kMinInteractiveDimension,
  );

  TextPainter paint(String text, TextStyle? style, {int? maxLines}) =>
      TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: maxLines,
      );

  var fitted = style;
  var widest = 0.0;
  for (final word in title.split(RegExp(r'\s+'))) {
    final painter = paint(word, style, maxLines: 1)..layout();
    widest = math.max(widest, painter.width);
    painter.dispose();
  }
  if (widest > room) {
    final size = style?.fontSize ?? 22;
    fitted = style?.copyWith(fontSize: size * room / widest * 0.97);
  }
  final lines = paint(title, fitted)..layout(maxWidth: room);
  // One line keeps the usual bar; only a title that wraps makes it taller.
  final wraps = lines.computeLineMetrics().length > 1;
  final height = wraps
      ? math.max(kToolbarHeight, lines.height + 16)
      : kToolbarHeight;
  lines.dispose();

  return AppBar(
    leading: leading,
    actions: actions,
    toolbarHeight: height,
    title: Text(
      title,
      key: titleKey,
      style: fitted,
      softWrap: true,
      overflow: TextOverflow.visible,
    ),
  );
}
