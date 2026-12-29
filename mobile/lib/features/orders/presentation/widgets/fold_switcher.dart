import 'package:flutter/material.dart';

// Swaps [child] (matched by key) by folding the old one closed while the new
// one opens, both fading, so a live change on a page or sheet doesn't jump.
// No movement when the phone asks for reduced motion.
class FoldSwitcher extends StatelessWidget {
  const FoldSwitcher({super.key, required this.child});

  static const Duration duration = Duration(milliseconds: 300);

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : duration,
      switchInCurve: Curves.easeInOutCubic,
      switchOutCurve: Curves.easeInOutCubic,
      layoutBuilder: (current, previous) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [...previous, ?current],
      ),
      transitionBuilder: (child, animation) => SizeTransition(
        sizeFactor: animation,
        alignment: Alignment.topCenter,
        child: FadeTransition(opacity: animation, child: child),
      ),
      child: child,
    );
  }
}
