import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../theme/app_theme.dart';
import 'scroll_edge_fade.dart';

// Chips on a single line that scroll sideways, fading at whichever edge has
// more chips past it.
class ChipRow extends StatelessWidget {
  const ChipRow({
    super.key,
    required this.children,
    this.padding = const EdgeInsets.symmetric(horizontal: AppSpacing.md),
    this.spacing = AppSpacing.sm,
    this.controller,
  });

  static const double _fade = 24;

  final List<Widget> children;
  final EdgeInsetsGeometry padding;
  final double spacing;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    return ScrollEdgeFade.horizontal(
      fade: _fade,
      child: SingleChildScrollView(
        controller: controller,
        scrollDirection: Axis.horizontal,
        padding: padding,
        child: Row(
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) SizedBox(width: spacing),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

// A chip in a [ChipRow]. When the row opens with an [active] chip past its
// far edge, the row starts scrolled just far enough to show it.
class OpenInView extends StatefulWidget {
  const OpenInView({super.key, required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  State<OpenInView> createState() => _OpenInViewState();
}

class _OpenInViewState extends State<OpenInView> {
  @override
  void initState() {
    super.initState();
    if (!widget.active) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _show());
  }

  void _show() {
    if (!mounted) return;
    final chip = context.findRenderObject();
    final position = Scrollable.maybeOf(context)?.position;
    if (chip == null || position == null || !position.hasContentDimensions) {
      return;
    }
    final end = RenderAbstractViewport.of(chip).getOffsetToReveal(chip, 1);
    if (end.offset <= position.pixels) return;
    // Clear of the fade over the row's edge.
    position.jumpTo(
      math.min(end.offset + ChipRow._fade, position.maxScrollExtent),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
