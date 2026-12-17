import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';

// The customer's "Collected" moment: a green circle pops in and a
// tick draws itself, where the pickup QR was. [animate] is true when the
// vendor collects while the customer is looking; an order opened already
// collected shows the finished tick. No movement with reduced motion.
class CollectedTick extends StatefulWidget {
  const CollectedTick({
    super.key,
    this.animate = true,
    this.size = 72,
    this.title = 'Collected!',
    this.message = 'Enjoy your food!',
  });

  static const Duration duration = Duration(milliseconds: 900);

  final bool animate;
  final double size;
  final String title;
  final String message;

  @override
  State<CollectedTick> createState() => _CollectedTickState();
}

class _CollectedTickState extends State<CollectedTick>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: CollectedTick.duration,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller.isAnimating || _controller.value > 0) return;
    if (widget.animate && !MediaQuery.disableAnimationsOf(context)) {
      _controller.forward();
    } else {
      _controller.value = 1;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final green = theme.colorScheme.primary;
    // The circle springs in over the first half, the tick draws over the
    // second, and the words fade up with it.
    final pop = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0, 0.55, curve: Curves.elasticOut),
    );
    final draw = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.35, 0.85, curve: Curves.easeOutCubic),
    );
    final words = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.5, 1, curve: Curves.easeOut),
    );
    return Padding(
      key: const ValueKey('collected-tick'),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedBuilder(
            animation: _controller,
            builder: (context, _) => Transform.scale(
              scale: pop.value,
              child: SizedBox.square(
                dimension: widget.size,
                child: CustomPaint(
                  painter: _TickPainter(
                    progress: draw.value,
                    fill: green,
                    ring: AppColors.primaryPale,
                    tick: theme.colorScheme.onPrimary,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          FadeTransition(
            opacity: words,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0, 0.3),
                end: Offset.zero,
              ).animate(words),
              child: Column(
                children: [
                  Text(
                    widget.title,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: green,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    widget.message,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TickPainter extends CustomPainter {
  const _TickPainter({
    required this.progress,
    required this.fill,
    required this.ring,
    required this.tick,
  });

  final double progress;
  final Color fill;
  final Color ring;
  final Color tick;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    canvas.drawCircle(centre, radius, Paint()..color = ring);
    canvas.drawCircle(centre, radius * 0.8, Paint()..color = fill);
    if (progress <= 0) return;
    final s = size.shortestSide;
    final path = Path()
      ..moveTo(s * 0.3, s * 0.52)
      ..lineTo(s * 0.44, s * 0.66)
      ..lineTo(s * 0.71, s * 0.38);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * math.min(progress, 1)),
      Paint()
        ..color = tick
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.08
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_TickPainter old) => old.progress != progress;
}
