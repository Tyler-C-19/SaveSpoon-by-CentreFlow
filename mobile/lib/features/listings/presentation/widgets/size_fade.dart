import 'package:flutter/material.dart';

const Duration sizeFadeDuration = Duration(milliseconds: 300);
const Curve sizeFadeCurve = Curves.easeInOutCubic;

Duration sizeFadeDurationOf(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ? Duration.zero : sizeFadeDuration;

// Swaps [child] (matched by key): the old one folds closed and the new one
// opens, both fading, so whatever sits below slides along with them.
// With [inTurn] the old one fades out in the first half and the new one fades
// in during the second, so two lines of text never show over each other.
class SizeFadeSwitcher extends StatelessWidget {
  const SizeFadeSwitcher({
    super.key,
    required this.child,
    this.axis = Axis.vertical,
    this.inTurn = false,
  });

  final Widget child;
  final Axis axis;
  final bool inTurn;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: sizeFadeDurationOf(context),
      switchInCurve: sizeFadeCurve,
      switchOutCurve: sizeFadeCurve,
      layoutBuilder: (current, previous) => axis == Axis.vertical
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [...previous, ?current],
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [...previous, ?current],
            ),
      transitionBuilder: (child, animation) => SizeTransition(
        sizeFactor: animation,
        axis: axis,
        alignment: AlignmentDirectional.topStart,
        child: FadeTransition(
          opacity: inTurn
              ? CurvedAnimation(
                  parent: animation,
                  curve: const Interval(0.5, 1),
                )
              : animation,
          child: child,
        ),
      ),
      child: child,
    );
  }
}

// Opens to its full height while fading in the first time it shows; without
// [animate] it is there at once.
class SizeFadeIn extends StatefulWidget {
  const SizeFadeIn({super.key, required this.child, this.animate = true});

  final Widget child;
  final bool animate;

  @override
  State<SizeFadeIn> createState() => _SizeFadeInState();
}

class _SizeFadeInState extends State<SizeFadeIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: sizeFadeDuration,
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _controller,
    curve: sizeFadeCurve,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller.isDismissed) {
      if (!widget.animate || MediaQuery.disableAnimationsOf(context)) {
        _controller.value = 1;
      } else {
        _controller.forward();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizeTransition(
      sizeFactor: _curve,
      alignment: AlignmentDirectional.topStart,
      child: FadeTransition(opacity: _curve, child: widget.child),
    );
  }
}

// Closes along [axis] and fades out while [leaving]; opens again if it stops
// leaving. Calls [onGone] once fully closed.
class SizeFadeLeave extends StatefulWidget {
  const SizeFadeLeave({
    super.key,
    required this.leaving,
    required this.child,
    this.onGone,
    this.axis = Axis.vertical,
  });

  final bool leaving;
  final Widget child;
  final VoidCallback? onGone;
  final Axis axis;

  @override
  State<SizeFadeLeave> createState() => _SizeFadeLeaveState();
}

class _SizeFadeLeaveState extends State<SizeFadeLeave>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: sizeFadeDuration,
    value: widget.leaving ? 0 : 1,
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _controller,
    curve: sizeFadeCurve,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller.duration = sizeFadeDurationOf(context);
  }

  @override
  void didUpdateWidget(SizeFadeLeave old) {
    super.didUpdateWidget(old);
    if (widget.leaving && !old.leaving) {
      _controller.reverse().whenComplete(() {
        if (mounted && widget.leaving) widget.onGone?.call();
      });
    } else if (!widget.leaving && old.leaving) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: widget.leaving,
      child: SizeTransition(
        sizeFactor: _curve,
        axis: widget.axis,
        alignment: AlignmentDirectional.topStart,
        child: FadeTransition(opacity: _curve, child: widget.child),
      ),
    );
  }
}
