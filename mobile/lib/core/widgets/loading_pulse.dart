import 'package:flutter/material.dart';

// Fades [sliver] gently in and out while something loads; still when the phone
// asks for less motion.
class SliverLoadingPulse extends StatefulWidget {
  const SliverLoadingPulse({super.key, required this.sliver});

  final Widget sliver;

  @override
  State<SliverLoadingPulse> createState() => _SliverLoadingPulseState();
}

class _SliverLoadingPulseState extends State<SliverLoadingPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  late final Animation<double> _opacity = Tween(
    begin: 1.0,
    end: 0.45,
  ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller
        ..stop()
        ..value = 0;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SliverFadeTransition(opacity: _opacity, sliver: widget.sliver);
}
