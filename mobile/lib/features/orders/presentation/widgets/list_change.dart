import 'package:flutter/material.dart';

// A list entry that grows and fades in when it [arriving], and folds and
// fades away when [leaving], then calls [onGone]. Entries that stay just
// show their child. No movement when the phone asks for reduced motion.
class ListChange extends StatefulWidget {
  const ListChange({
    super.key,
    required this.child,
    this.arriving = false,
    this.leaving = false,
    this.onGone,
  });

  // Arriving is a little slower than leaving.
  static const Duration arriveDuration = Duration(milliseconds: 450);
  static const Duration leaveDuration = Duration(milliseconds: 300);

  final Widget child;
  final bool arriving;
  final bool leaving;
  final VoidCallback? onGone;

  @override
  State<ListChange> createState() => _ListChangeState();
}

class _ListChangeState extends State<ListChange>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: ListChange.arriveDuration,
    reverseDuration: ListChange.leaveDuration,
    value: widget.arriving ? 0 : 1,
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeInOut,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    _controller
      ..duration = still ? Duration.zero : ListChange.arriveDuration
      ..reverseDuration = still ? Duration.zero : ListChange.leaveDuration;
    if (widget.leaving) {
      _leave();
    } else if (_controller.value < 1 && !_controller.isAnimating) {
      _controller.forward();
    }
  }

  @override
  void didUpdateWidget(ListChange old) {
    super.didUpdateWidget(old);
    if (widget.leaving && !old.leaving) {
      _leave();
    } else if (!widget.leaving && old.leaving) {
      _controller.forward();
    }
  }

  void _leave() {
    _controller.reverse().whenComplete(() {
      if (mounted && widget.leaving) widget.onGone?.call();
    });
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
        alignment: Alignment.topCenter,
        child: FadeTransition(opacity: _curve, child: widget.child),
      ),
    );
  }
}
