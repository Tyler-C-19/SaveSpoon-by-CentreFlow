import 'package:flutter/material.dart';

import '../../../../core/widgets/dialog_buttons.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';

// A dialog's words when they may run longer than the screen: they scroll
// between the pinned title and buttons, fading at an edge with more past it.
class DialogBody extends StatelessWidget {
  const DialogBody({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      ScrollEdgeFade(child: SingleChildScrollView(child: child));
}

// A dialog's title that wraps only between words: a word too wide for the
// dialog is drawn a little smaller instead of being split.
class DialogTitle extends StatelessWidget {
  const DialogTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style =
        theme.dialogTheme.titleTextStyle ?? theme.textTheme.headlineSmall;
    final room = DialogButtons.dialogRow(context);
    var widest = 0.0;
    for (final word in text.split(' ')) {
      final painter = TextPainter(
        text: TextSpan(text: word, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      if (painter.width > widest) widest = painter.width;
      painter.dispose();
    }
    final size = style?.fontSize ?? 22;
    return Text(
      text,
      style: widest <= room || room <= 0
          ? null
          : TextStyle(fontSize: size * room / widest * 0.97),
    );
  }
}
