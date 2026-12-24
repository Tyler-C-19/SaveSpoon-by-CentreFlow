import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../orders/presentation/pages/order_confirmation_page.dart'
    show OrderConfirmationPage;

// The server's message is "This account has been suspended: <reason>. If you
// think this is a mistake, email ...". The reason goes in the red box.
({String? reason, String rest}) suspensionParts(String message) {
  final match = RegExp(
    r'^This account has been suspended: (.+?)\.\s+(If you think.*)$',
    dotAll: true,
  ).firstMatch(message.trim());
  if (match == null) return (reason: null, rest: message);
  return (reason: match.group(1), rest: match.group(2)!);
}

// Shown once when an admin suspends the signed-in account: a red circle
// springs in like Order Cancelled, a gavel is raised and comes down on it,
// then the reason fades in.
class AccountSuspendedPage extends StatefulWidget {
  const AccountSuspendedPage({
    super.key,
    required this.message,
    required this.onDone,
  });

  final String message;
  final VoidCallback onDone;

  @override
  State<AccountSuspendedPage> createState() => _AccountSuspendedPageState();
}

class _AccountSuspendedPageState extends State<AccountSuspendedPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: OrderConfirmationPage.animationTime,
  );

  late final Animation<double> _circle = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0, 0.4, curve: Curves.elasticOut),
  );
  late final Animation<double> _swing = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.3, 0.6, curve: Curves.easeIn),
  );
  // The circle gives a little under the blow.
  late final Animation<double> _thud = TweenSequence<double>([
    TweenSequenceItem(tween: ConstantTween(1), weight: 60),
    TweenSequenceItem(tween: Tween(begin: 1, end: 0.92), weight: 6),
    TweenSequenceItem(
      tween: Tween(
        begin: 0.92,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.elasticOut)),
      weight: 34,
    ),
  ]).animate(_controller);
  late final Animation<double> _content = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.6, 1, curve: Curves.easeOut),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller.isAnimating || _controller.isCompleted) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _afterAnimation(Widget child) => AnimatedBuilder(
    animation: _controller,
    builder: (context, child) =>
        IgnorePointer(ignoring: !_controller.isCompleted, child: child),
    child: FadeTransition(opacity: _content, child: child),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final parts = suspensionParts(widget.message);

    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  children: [
                    const SizedBox(height: AppSpacing.lg),
                    Center(
                      child: ScaleTransition(
                        scale: _circle,
                        child: ScaleTransition(
                          scale: _thud,
                          child: Container(
                            key: const ValueKey('account-suspended-mark'),
                            width: 80,
                            height: 80,
                            decoration: BoxDecoration(
                              color: colors.error,
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: AnimatedBuilder(
                              animation: _swing,
                              builder: (context, _) => CustomPaint(
                                size: const Size.square(40),
                                painter: GavelPainter(
                                  raised: 1 - _swing.value,
                                  color: colors.onError,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _afterAnimation(
                      SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.05),
                          end: Offset.zero,
                        ).animate(_content),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Account Suspended',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.headlineMedium,
                            ),
                            const SizedBox(height: AppSpacing.md),
                            if (parts.reason case final reason?)
                              Container(
                                key: const ValueKey('account-suspended-reason'),
                                padding: const EdgeInsets.all(AppSpacing.md),
                                margin: const EdgeInsets.only(
                                  bottom: AppSpacing.md,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.errorContainer,
                                  borderRadius: BorderRadius.circular(
                                    AppRadius.md,
                                  ),
                                ),
                                child: Text(
                                  'Reason: $reason',
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.bodyLarge?.copyWith(
                                    color: colors.onErrorContainer,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            Text(
                              parts.rest,
                              key: const ValueKey('account-suspended-help'),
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
              ),
              _afterAnimation(
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: AppButton(label: 'Log Out', onPressed: widget.onDone),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// The Material gavel, drawn in its own parts so only the hammer moves: raised
// 1 holds it up, 0 has it resting where the icon shows it, over its block.
class GavelPainter extends CustomPainter {
  const GavelPainter({required this.raised, required this.color});

  final double raised;
  final Color color;

  static const double _design = 24;
  // The end of the handle, which the hammer turns around.
  static const Offset _pivot = Offset(20.8, 20.8);
  static const double _lift = math.pi / 4;

  static Path _shape(List<Offset> points) => Path()..addPolygon(points, true);

  static final Path _block = Path()..addRect(const Rect.fromLTWH(1, 21, 12, 2));
  static final Path _hammer = Path()
    ..addPath(
      _shape(const [
        Offset(5.245, 8.07),
        Offset(8.075, 5.243),
        Offset(22.215, 19.385),
        Offset(19.387, 22.213),
      ]),
      Offset.zero,
    )
    ..addPath(
      _shape(const [
        Offset(12.317, 1),
        Offset(17.974, 6.656),
        Offset(15.144, 9.486),
        Offset(9.49, 3.826),
      ]),
      Offset.zero,
    )
    ..addPath(
      _shape(const [
        Offset(3.825, 9.485),
        Offset(9.482, 15.142),
        Offset(6.654, 17.97),
        Offset(0.997, 12.313),
      ]),
      Offset.zero,
    );

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    canvas
      ..save()
      ..scale(size.width / _design)
      ..drawPath(_block, paint)
      ..translate(_pivot.dx, _pivot.dy)
      ..rotate(_lift * raised)
      ..translate(-_pivot.dx, -_pivot.dy)
      ..drawPath(_hammer, paint)
      ..restore();
  }

  @override
  bool shouldRepaint(GavelPainter oldDelegate) =>
      oldDelegate.raised != raised || oldDelegate.color != color;
}
