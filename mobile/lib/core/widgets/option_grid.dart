import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/large_text.dart';

// Options sit in even columns, so every chip in a group is the same width.
// Ticks are left out: they would push the label off centre.
//
// With [labels] instead of [columns], it picks 3 a row when every label is
// short and the text is its normal size, otherwise 2, and 1 when a label
// still won't fit on one line.
class OptionGrid extends StatelessWidget {
  const OptionGrid({
    super.key,
    this.columns,
    this.labels = const [],
    required this.children,
  });

  // Room a chip takes around its label: its padding and border.
  static const double chipPadding = 36;

  final int? columns;
  final List<String> labels;
  final List<Widget> children;

  static double widthFor(double maxWidth, int columns) =>
      (maxWidth - AppSpacing.sm * (columns - 1)) / columns;

  static int columnsFor(
    BuildContext context,
    double maxWidth,
    List<String> labels,
  ) {
    if (labels.isEmpty) return 2;
    final style = Theme.of(context).textTheme.labelLarge;
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    var widest = 0.0;
    for (final label in labels) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      if (painter.width > widest) widest = painter.width;
      painter.dispose();
    }
    bool fits(int columns) =>
        widest + chipPadding <= widthFor(maxWidth, columns);
    if (!LargeText.isLarge(context) && fits(3)) return 3;
    if (fits(2)) return 2;
    return 1;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final count =
            columns ?? columnsFor(context, constraints.maxWidth, labels);
        final width = widthFor(constraints.maxWidth, count);
        return Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final child in children) SizedBox(width: width, child: child),
          ],
        );
      },
    );
  }
}

// A chip label that fills the chip, centred; one line, and on two only when
// the grid is already one chip a row.
class OptionLabel extends StatelessWidget {
  const OptionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: Text(
        text,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}
