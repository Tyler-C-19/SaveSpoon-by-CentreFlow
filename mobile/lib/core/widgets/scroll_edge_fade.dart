import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../utils/large_text.dart';

// Fades a scrolling list out at an edge while there is more to see past it,
// growing over the first [fade] of scrolling so it never snaps on or off. It
// eases in and out, so neither end of it shows as a line. Up and down it is
// always taller than a line of text, so no line looks sliced.
// [child] is the scrollable (or holds it). [axis] picks top/bottom or
// left/right; [start] and [end] switch each edge's fade on or off. With
// [color], the edge fades into that colour painted over the list instead of
// turning see-through, for lists over a background of another colour.
class ScrollEdgeFade extends StatefulWidget {
  const ScrollEdgeFade({
    super.key,
    required this.child,
    this.maskKey,
    this.fade = _line,
    this.axis = Axis.vertical,
    this.start = true,
    this.end = true,
    this.color,
    this.fullAfter,
  });

  const ScrollEdgeFade.horizontal({
    super.key,
    required this.child,
    this.maskKey,
    this.fade = 24,
    this.start = true,
    this.end = true,
    this.color,
    this.fullAfter,
  }) : axis = Axis.horizontal;

  final Widget child;
  final Key? maskKey;
  final double fade;
  final Axis axis;
  final bool start;
  final bool end;
  final Color? color;
  // How much must be hidden past an edge for its full fade; [fade] when null.
  // Short text that hides only part of a line needs it sooner.
  final double? fullAfter;

  // Taller than a line of body text at its normal size.
  static const double _line = 28;

  // How much of the list shows at even steps in from the edge.
  static const List<double> _shown = [0, 0.1, 0.35, 0.65, 0.9, 1];

  @override
  State<ScrollEdgeFade> createState() => _ScrollEdgeFadeState();
}

class _ScrollEdgeFadeState extends State<ScrollEdgeFade> {
  // How strong each edge's fade is, 0 to 1.
  double _before = 0;
  double _after = 0;

  double get _fade => widget.axis == Axis.horizontal
      ? widget.fade
      : math.max(
          widget.fade,
          ScrollEdgeFade._line * math.max(1, LargeText.scaleOf(context)),
        );

  // Something that scrolls inside the list, such as a text box on several
  // lines, says nothing about the list's own edges.
  bool _changed(Notification note) => switch (note) {
    ScrollMetricsNotification(depth: 0, :final metrics) ||
    ScrollNotification(depth: 0, :final metrics) => _update(metrics),
    _ => false,
  };

  bool _update(ScrollMetrics metrics) {
    if (metrics.axis != widget.axis) return false;
    double strength(bool on, double extent) => on && extent > 0.5
        ? (extent / (widget.fullAfter ?? _fade)).clamp(0.0, 1.0)
        : 0;
    final before = strength(widget.start, metrics.extentBefore);
    final after = strength(widget.end, metrics.extentAfter);
    if (before == _before && after == _after) return false;
    void apply() {
      if (!mounted) return;
      setState(() {
        _before = before;
        _after = after;
      });
    }

    // A list that changes size while laid out reports it mid-layout, when
    // the fade can't be rebuilt yet: it follows on the next frame.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => apply());
    } else {
      apply();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final fade = _fade;
    final vertical = widget.axis == Axis.vertical;
    final rtl =
        !vertical && Directionality.maybeOf(context) == TextDirection.rtl;
    final color = widget.color;
    if (color != null) {
      Widget edge(double strength, {required bool before}) {
        return Positioned(
          left: vertical ? 0 : (before == !rtl ? 0 : null),
          right: vertical ? 0 : (before == !rtl ? null : 0),
          top: vertical ? (before ? 0 : null) : 0,
          bottom: vertical ? (before ? null : 0) : 0,
          width: vertical ? null : fade,
          height: vertical ? fade : null,
          child: IgnorePointer(
            child: Visibility(
              visible: strength > 0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: vertical
                        ? (before
                              ? Alignment.topCenter
                              : Alignment.bottomCenter)
                        : ((before == !rtl)
                              ? Alignment.centerLeft
                              : Alignment.centerRight),
                    end: vertical
                        ? (before
                              ? Alignment.bottomCenter
                              : Alignment.topCenter)
                        : ((before == !rtl)
                              ? Alignment.centerRight
                              : Alignment.centerLeft),
                    colors: [
                      for (final shown in ScrollEdgeFade._shown)
                        color.withValues(
                          alpha: color.a * strength * (1 - shown),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      }

      return NotificationListener<ScrollMetricsNotification>(
        onNotification: _changed,
        child: NotificationListener<ScrollNotification>(
          onNotification: _changed,
          child: Stack(
            key: widget.maskKey,
            children: [
              widget.child,
              edge(_before, before: true),
              edge(_after, before: false),
            ],
          ),
        ),
      );
    }
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: _changed,
      child: NotificationListener<ScrollNotification>(
        onNotification: _changed,
        child: ShaderMask(
          key: widget.maskKey,
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) {
            final length = vertical ? bounds.height : bounds.width;
            final edge = length <= 0 ? 0.0 : (fade / length).clamp(0.0, 0.5);
            const shown = ScrollEdgeFade._shown;
            const steps = [0, 1, 2, 3, 4, 5];
            return LinearGradient(
              begin: vertical
                  ? Alignment.topCenter
                  : (rtl ? Alignment.centerRight : Alignment.centerLeft),
              end: vertical
                  ? Alignment.bottomCenter
                  : (rtl ? Alignment.centerLeft : Alignment.centerRight),
              colors: [
                for (final step in steps)
                  Colors.white.withValues(
                    alpha: 1 - _before * (1 - shown[step]),
                  ),
                for (final step in steps.reversed)
                  Colors.white.withValues(
                    alpha: 1 - _after * (1 - shown[step]),
                  ),
              ],
              stops: [
                for (final step in steps) edge * step / 5,
                for (final step in steps.reversed) 1 - edge * step / 5,
              ],
            ).createShader(bounds);
          },
          child: widget.child,
        ),
      ),
    );
  }
}
