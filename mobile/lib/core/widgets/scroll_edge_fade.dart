import 'package:flutter/material.dart';

// Fades a scrolling list out at its top or bottom while there is more to see
// there: the order dialog's lines, and Order
// Placed and Payment Failed above their buttons. [child] is the scrollable.
class ScrollEdgeFade extends StatefulWidget {
  const ScrollEdgeFade({
    super.key,
    required this.child,
    this.maskKey,
    this.fade = 28,
  });

  final Widget child;
  final Key? maskKey;
  final double fade;

  @override
  State<ScrollEdgeFade> createState() => _ScrollEdgeFadeState();
}

class _ScrollEdgeFadeState extends State<ScrollEdgeFade> {
  bool _moreAbove = false;
  bool _moreBelow = false;

  bool _update(ScrollMetrics metrics) {
    if (metrics.axis != Axis.vertical) return false;
    final above = metrics.extentBefore > 0.5;
    final below = metrics.extentAfter > 0.5;
    if (above != _moreAbove || below != _moreBelow) {
      setState(() {
        _moreAbove = above;
        _moreBelow = below;
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final fade = widget.fade;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (note) => _update(note.metrics),
      child: NotificationListener<ScrollNotification>(
        onNotification: (note) => _update(note.metrics),
        child: ShaderMask(
          key: widget.maskKey,
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              _moreAbove ? Colors.transparent : Colors.white,
              Colors.white,
              Colors.white,
              _moreBelow ? Colors.transparent : Colors.white,
            ],
            stops: [
              0,
              (fade / bounds.height).clamp(0.0, 0.5),
              (1 - fade / bounds.height).clamp(0.5, 1.0),
              1,
            ],
          ).createShader(bounds),
          child: widget.child,
        ),
      ),
    );
  }
}
