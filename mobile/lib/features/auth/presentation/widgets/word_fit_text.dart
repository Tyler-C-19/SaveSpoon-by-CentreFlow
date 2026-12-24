import 'package:flutter/material.dart';

// Wraps between words like any Text, but lowers the font size when the
// longest word would not fit on one line, so no word is split.
class WordFitText extends StatelessWidget {
  const WordFitText(this.text, {super.key, this.style, this.textAlign});

  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final base = DefaultTextStyle.of(context).style.merge(style);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        var fitted = base;
        final maxWidth = constraints.maxWidth;
        if (maxWidth.isFinite && maxWidth > 0) {
          var widest = 0.0;
          for (final word in text.split(RegExp(r'\s+'))) {
            final painter = TextPainter(
              text: TextSpan(text: word, style: base),
              textDirection: direction,
              textScaler: scaler,
              maxLines: 1,
            )..layout();
            if (painter.width > widest) widest = painter.width;
            painter.dispose();
          }
          final fontSize = base.fontSize ?? 14;
          if (widest > maxWidth) {
            // A little under the exact ratio, as text scaling is not linear.
            fitted = base.copyWith(
              fontSize: fontSize * maxWidth / widest * 0.97,
            );
          }
        }
        return Text(text, style: fitted, textAlign: textAlign);
      },
    );
  }
}
