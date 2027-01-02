import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

// The end of the onboarding: the spoon mark pops in with a burst of
// confetti and a welcome, then fades away on its own or when tapped.
class WelcomeBurst extends StatefulWidget {
  const WelcomeBurst({super.key, required this.name, required this.onDone});

  final String name;
  final VoidCallback onDone;

  static const Duration length = Duration(milliseconds: 2200);

  @override
  State<WelcomeBurst> createState() => _WelcomeBurstState();
}

class _WelcomeBurstState extends State<WelcomeBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _time = AnimationController(
    vsync: this,
    duration: WelcomeBurst.length,
  );
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _time
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) _finish();
      })
      ..forward();
  }

  void _finish() {
    if (_done) return;
    _done = true;
    widget.onDone();
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    // Worked out from the time directly: a Curve always maps the very end
    // to 1, which would bring the faded-out welcome back for a frame.
    final fade = _time.drive(_InAndOut());
    final pop = CurvedAnimation(
      parent: _time,
      curve: const Interval(0.05, 0.4, curve: Curves.elasticOut),
    );
    final burst = CurvedAnimation(
      parent: _time,
      curve: const Interval(0.1, 0.75, curve: Curves.easeOutCubic),
    );
    final name = widget.name;
    return Semantics(
      liveRegion: true,
      label: name.isEmpty
          ? 'Welcome to SaveSpoon'
          : 'Welcome to SaveSpoon, $name',
      excludeSemantics: true,
      child: GestureDetector(
        key: const ValueKey('welcome-burst'),
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: _finish,
        child: FadeTransition(
          opacity: fade,
          child: ColoredBox(
            color: AppColors.page.withValues(alpha: 0.96),
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (!still)
                  Positioned.fill(
                    child: AnimatedBuilder(
                      animation: burst,
                      builder: (context, _) => CustomPaint(
                        painter: _Confetti(burst.value, colors.primary),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ScaleTransition(
                        scale: still ? const AlwaysStoppedAnimation(1.0) : pop,
                        child: Container(
                          width: 120,
                          height: 120,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: colors.primaryContainer,
                            shape: BoxShape.circle,
                          ),
                          child: Image.asset(
                            'assets/images/mark.png',
                            width: 72,
                            height: 72,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      Text(
                        'Welcome to SaveSpoon',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: colors.primary,
                        ),
                      ),
                      if (name.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          "You're all set, $name.",
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// Fades in quickly, holds, and fades out at the end (0 at the very end).
class _InAndOut extends Animatable<double> {
  @override
  double transform(double t) {
    if (t < 0.1) return t / 0.1;
    if (t > 0.82) return ((1 - t) / 0.18).clamp(0.0, 1.0);
    return 1;
  }
}

// Bits of green and gold flying out from the middle and fading.
class _Confetti extends CustomPainter {
  _Confetti(this.t, this.green);

  final double t;
  final Color green;

  static const int count = 36;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    final centre = Offset(size.width / 2, size.height / 2 - 40);
    final reach = math.min(size.width, size.height) * 0.45;
    final random = math.Random(7);
    for (var i = 0; i < count; i++) {
      final angle = i / count * math.pi * 2 + random.nextDouble() * 0.3;
      final distance = reach * (0.55 + random.nextDouble() * 0.45) * t;
      final fall = 60 * t * t;
      final at =
          centre +
          Offset(math.cos(angle) * distance, math.sin(angle) * distance + fall);
      final color = i % 4 == 0
          ? green
          : AppColors.confetti[i % AppColors.confetti.length];
      final paint = Paint()..color = color.withValues(alpha: 1 - t);
      canvas.save();
      canvas.translate(at.dx, at.dy);
      canvas.rotate(angle + t * 6);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: 8, height: 4),
          const Radius.circular(1.5),
        ),
        paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_Confetti oldDelegate) => t != oldDelegate.t;
}
