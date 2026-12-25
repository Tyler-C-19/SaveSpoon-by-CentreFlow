import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../core/routing/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/large_text.dart';
import '../../../core/utils/text_breaks.dart';
import '../../../core/widgets/dialog_buttons.dart';
import '../../../core/widgets/scroll_edge_fade.dart';

// What the tour points at: the tab bar and the bell with the Profile chip.
// There is only one tab shell at a time, so the keys are shared.
abstract final class TourKeys {
  static final GlobalKey bar = GlobalKey(debugLabel: 'tour-bar');
  static final GlobalKey header = GlobalKey(debugLabel: 'tour-header');
}

// [page]: a whole page is the subject, so nothing is singled out.
enum TourTarget { tab, header, page }

class TourStep {
  const TourStep(
    this.title,
    this.body, {
    required this.icon,
    required this.target,
    this.tab,
    this.route,
  });

  final String title;
  final String body;
  // The same icon as on the tab or in the header.
  final IconData icon;
  final TourTarget target;
  // The tab it points at.
  final int? tab;
  // The page shown while it's on screen; null keeps the one showing.
  final String? route;
}

const String _helpBody = 'Want this tour again? Tap Take the App Tour in Help.';

const List<TourStep> customerTour = [
  TourStep(
    'Home',
    'For You, picked by SaveSpoon AI from what you like, then your '
        "favourites, food running out soon, what others saved today and "
        "what's new. Tap a card to see the food and its stall.",
    icon: Icons.home_outlined,
    target: TourTarget.tab,
    tab: 0,
    route: AppRoutes.customerHome,
  ),
  TourStep(
    'Search',
    'Search a food or stall name, or describe what you want, like "halal '
        'lunch under RM\u00A05", and SaveSpoon AI finds it. Filter, sort, or use '
        'the map.',
    icon: Icons.search,
    target: TourTarget.tab,
    tab: 1,
    route: AppRoutes.customerSearch,
  ),
  TourStep(
    'Cart',
    "What you're about to order, grouped by stall. Pay at Pickup or by card.",
    icon: Icons.shopping_cart_outlined,
    target: TourTarget.tab,
    tab: 2,
    route: AppRoutes.customerCart,
  ),
  TourStep(
    'Orders',
    'Your pickup codes, times and past orders. Rate a stall after you '
        'collect.',
    icon: Icons.receipt_long_outlined,
    target: TourTarget.tab,
    tab: 3,
    route: AppRoutes.customerOrders,
  ),
  TourStep(
    'Bell and Profile',
    'The bell shows order updates. Your profile picture or initials open My Profile.',
    icon: Icons.notifications_outlined,
    target: TourTarget.header,
  ),
  TourStep(
    'My Profile',
    'Your account details, password, food preferences, payment, '
        'notifications and location, Help, and Log Out. $_helpBody',
    icon: Icons.person_outline,
    target: TourTarget.page,
    route: AppRoutes.customerProfile,
  ),
];

const List<TourStep> vendorTour = [
  TourStep(
    'Home',
    "Your stall and rating, quick links to today's orders, sales history and "
        "Scan QR for pickup codes, then today's sales, the last 30 days and "
        'your best sellers.',
    icon: Icons.home_outlined,
    target: TourTarget.tab,
    tab: 0,
    route: AppRoutes.vendorHome,
  ),
  TourStep(
    'Listings',
    'All your food: listed, unlisted and sold out. Add new food here, or '
        'tap one to edit, relist or unlist it.',
    icon: Icons.fastfood_outlined,
    target: TourTarget.tab,
    tab: 1,
    route: AppRoutes.vendorListings,
  ),
  TourStep(
    'Orders',
    'New and upcoming orders, by pickup time. Confirm, mark collected or '
        'cancel here.',
    icon: Icons.receipt_long_outlined,
    target: TourTarget.tab,
    tab: 2,
    route: AppRoutes.vendorOrders,
  ),
  TourStep(
    'Bell and Profile',
    'The bell shows new orders and notices. Your profile picture or initials open My Profile.',
    icon: Icons.notifications_outlined,
    target: TourTarget.header,
  ),
  TourStep(
    'My Profile',
    'Your verification status, account details, password, stall details '
        'and payment methods, stall photos, notifications, Help, and Log Out. '
        '$_helpBody',
    icon: Icons.person_outline,
    target: TourTarget.page,
    route: AppRoutes.vendorProfile,
  ),
];

// Dims the screen except the part each step is about, with a note, Next and
// Skip Tour. Taps elsewhere do nothing until it ends.
class NavTour extends StatefulWidget {
  const NavTour({
    super.key,
    required this.steps,
    required this.tabCount,
    required this.onDone,
    this.onStep,
  });

  final List<TourStep> steps;
  final int tabCount;
  final VoidCallback onDone;
  // Shows the step's page, if it has one.
  final ValueChanged<TourStep>? onStep;

  @override
  State<NavTour> createState() => _NavTourState();
}

class _NavTourState extends State<NavTour> with WidgetsBindingObserver {
  static const double _inset = 6;

  int _index = 0;
  // The whole tour fades in when it starts and out when it ends.
  bool _shown = false;
  bool _ending = false;
  Rect? _hole;
  Rect? _bar;
  // The step [_hole] was measured for; its note waits until they match.
  int _holeFor = -1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Opening the first step's page changes the route, which can't happen
    // while this entry is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _shown = true);
      _show();
    });
  }

  @override
  void didChangeMetrics() => _measureSoon();

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _measureSoon() =>
      WidgetsBinding.instance.addPostFrameCallback((_) => _measure());

  Rect? _rectOf(GlobalKey key) {
    final self = context.findRenderObject();
    final target = key.currentContext?.findRenderObject();
    if (self is! RenderBox || target is! RenderBox || !target.hasSize) {
      return null;
    }
    final topLeft = self.globalToLocal(target.localToGlobal(Offset.zero));
    return topLeft & target.size;
  }

  // Opens the step's page, then measures once it has been laid out.
  void _show() {
    widget.onStep?.call(widget.steps[_index]);
    _measure();
    _measureSoon();
  }

  Future<void> _measure() async {
    if (!mounted) return;
    final bar = _rectOf(TourKeys.bar);
    final step = widget.steps[_index];
    final tab = step.tab;
    Rect? hole;
    switch (step.target) {
      case TourTarget.tab:
        if (tab != null && bar != null) {
          final slot = bar.width / widget.tabCount;
          // A pill inside the bar around the tab, like its own highlight,
          // nearly the bar's height so a count on the icon is inside it.
          hole = Rect.fromLTRB(
            bar.left + slot * tab + _inset,
            bar.top + 2,
            bar.left + slot * (tab + 1) - _inset,
            bar.bottom - 2,
          );
        }
      case TourTarget.header:
        hole = _rectOf(TourKeys.header)?.inflate(_inset);
      case TourTarget.page:
        hole = null;
    }
    if (hole == _hole && bar == _bar && _holeFor == _index) return;
    setState(() {
      _hole = hole;
      _bar = bar;
      _holeFor = _index;
    });
  }

  static const Duration _fade = Duration(milliseconds: 250);

  Future<void> _end() async {
    if (_ending) return;
    setState(() {
      _ending = true;
      _shown = false;
    });
    if (!MediaQuery.disableAnimationsOf(context)) {
      await Future<void>.delayed(_fade);
    }
    if (mounted) widget.onDone();
  }

  void _back() {
    if (_index == 0) return;
    setState(() => _index--);
    _show();
  }

  void _next() {
    if (_index >= widget.steps.length - 1) {
      _end();
      return;
    }
    setState(() => _index++);
    _show();
  }

  @override
  Widget build(BuildContext context) {
    final step = widget.steps[_index];
    final hole = _hole;
    final bar = _bar;
    final still = MediaQuery.disableAnimationsOf(context);
    final duration = still ? Duration.zero : const Duration(milliseconds: 300);
    final size = MediaQuery.sizeOf(context);
    final last = _index == widget.steps.length - 1;
    final theme = Theme.of(context);
    // Kept in from the screen's sides like a dialog.
    final side = DialogButtons.sideInset(context);
    final card = Material(
      key: const ValueKey('tour-card'),
      color: theme.colorScheme.surface,
      elevation: 6,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: Padding(
        padding: EdgeInsets.all(dialogSide(context)),
        child: Semantics(
          liveRegion: true,
          container: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // When space is short the words scroll; the step count, Skip
              // Tour and the buttons stay. The card itself stays: its words
              // fade out, the next step's fade in, and its height glides
              // between the two.
              Flexible(
                child: ScrollEdgeFade(
                  child: SingleChildScrollView(
                    child: _StepSwitcher(
                      duration: duration,
                      child: KeyedSubtree(
                        key: ValueKey(_index),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  step.icon,
                                  color: theme.colorScheme.primary,
                                  size: LargeText.buttonIcon(context, 22),
                                ),
                                SizedBox(
                                  width: LargeText.gap(context, AppSpacing.sm),
                                ),
                                Expanded(
                                  child: Text(
                                    step.title,
                                    key: const ValueKey('tour-title'),
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            _StepBody(step.body),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              // As tall with or without Skip Tour, so the last step keeps
              // the same gaps.
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  children: [
                    Expanded(
                      // The count changes with the words, not before them.
                      child: AnimatedSwitcher(
                        duration: duration,
                        layoutBuilder: (current, previous) => Stack(
                          alignment: AlignmentDirectional.centerStart,
                          children: [...previous, ?current],
                        ),
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: CurvedAnimation(
                            parent: animation,
                            curve: _StepSwitcherState.wordsIn,
                          ),
                          child: child,
                        ),
                        child: Text(
                          '${_index + 1} of ${widget.steps.length}',
                          key: ValueKey('tour-count-$_index'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppColors.textMuted,
                          ),
                        ),
                      ),
                    ),
                    // Nothing left to skip on the last step.
                    if (!last)
                      TextButton(
                        key: const ValueKey('tour-skip'),
                        onPressed: _end,
                        child: const Text(
                          'Skip Tour',
                          textAlign: TextAlign.center,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              DialogButtons(
                width: size.width - (side + dialogSide(context)) * 2,
                mainFirst: [
                  FilledButton(
                    key: const ValueKey('tour-next'),
                    onPressed: _next,
                    child: Text(
                      last ? 'Done' : 'Next',
                      textAlign: TextAlign.center,
                    ),
                  ),
                  if (_index > 0)
                    OutlinedButton(
                      key: const ValueKey('tour-back'),
                      onPressed: _back,
                      child: const Text('Back', textAlign: TextAlign.center),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    return AnimatedOpacity(
      opacity: _shown ? 1 : 0,
      duration: still ? Duration.zero : _fade,
      curve: Curves.easeInOut,
      child: IgnorePointer(
        ignoring: _ending,
        child: _tourStack(hole, bar, step, card, size, duration),
      ),
    );
  }

  Widget _tourStack(
    Rect? hole,
    Rect? bar,
    TourStep step,
    Widget card,
    Size size,
    Duration duration,
  ) {
    final measured = hole != null && _holeFor == _index;
    final below =
        step.target != TourTarget.tab &&
        hole != null &&
        hole.center.dy < size.height / 2;
    // Between tabs the window slides along the bar; moving anywhere else it
    // opens in place, and the note fades across. The note goes above the
    // bar, and above or below anything else, wherever there's more room.
    final region = step.target == TourTarget.tab ? 'bar' : '$_index';
    // Where the note sits: while that stays the same the note stays and only
    // its words change; moving elsewhere, the new one fades in over the old.
    final place = step.target == TourTarget.tab
        ? 'bar'
        : '${step.target.name}-$below';
    final side = DialogButtons.sideInset(context);
    return Stack(
      key: const ValueKey('nav-tour'),
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: () {},
            child: hole == null
                ? const CustomPaint(painter: _Dim(null, AppColors.tourDim))
                : TweenAnimationBuilder<Rect?>(
                    key: ValueKey(region),
                    tween: RectTween(
                      begin: Rect.fromCenter(
                        center: hole.center,
                        width: 0,
                        height: 0,
                      ),
                      end: hole,
                    ),
                    duration: duration,
                    curve: Curves.easeOutCubic,
                    builder: (context, rect, _) =>
                        CustomPaint(painter: _Dim(rect, AppColors.tourDim)),
                  ),
          ),
        ),
        // Nothing to point at: the note in the middle, so Next still works.
        if (hole == null && _holeFor == _index)
          Positioned.fill(
            child: Center(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: side,
                  vertical: AppSpacing.lg,
                ),
                child: card,
              ),
            ),
          ),
        if (measured)
          Positioned.fill(
            // The new note fades in on top while the old one stays solid
            // under it, so the screen behind barely shows through mid-way.
            child: AnimatedSwitcher(
              duration: duration,
              layoutBuilder: (current, previous) =>
                  Stack(children: [...previous, ?current]),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: child.key == ValueKey(place)
                    ? animation
                    // The old note only goes once the new one is mostly in.
                    : CurvedAnimation(
                        parent: animation,
                        curve: const Interval(0, 0.4),
                      ),
                child: child,
              ),
              child: SizedBox.expand(
                key: ValueKey(place),
                child: Stack(
                  children: [
                    Positioned(
                      left: side,
                      right: side,
                      top: below ? hole.bottom + AppSpacing.md : null,
                      bottom: below
                          ? null
                          : size.height -
                                (step.target == TourTarget.tab
                                    ? (bar ?? hole).top
                                    : hole.top) +
                                AppSpacing.md,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: math.max(
                            0,
                            below
                                ? size.height - hole.bottom - AppSpacing.md * 2
                                : (step.target == TourTarget.tab
                                          ? (bar ?? hole).top
                                          : hole.top) -
                                      AppSpacing.md * 2,
                          ),
                        ),
                        child: card,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

// A step's words, with "SaveSpoon AI" in green with its sparkle, as it
// appears across the app.
class _StepBody extends StatelessWidget {
  const _StepBody(this.text);

  final String text;

  static const String _ai = 'SaveSpoon AI';

  @override
  Widget build(BuildContext context) {
    final parts = text.split(_ai);
    if (parts.length == 1) return Text(text);
    final green = Theme.of(context).colorScheme.primary;
    return Text.rich(
      TextSpan(
        children: [
          for (var i = 0; i < parts.length; i++) ...[
            if (i > 0)
              // One piece, so the sparkle never sits on another line. The
              // text around it already scales it.
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: MediaQuery.withNoTextScaling(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        WidgetSpan(
                          alignment: PlaceholderAlignment.middle,
                          child: Padding(
                            padding: const EdgeInsets.only(right: 2),
                            child: Icon(
                              Icons.auto_awesome,
                              size: 16,
                              color: green,
                            ),
                          ),
                        ),
                        TextSpan(text: unbroken(_ai)),
                      ],
                    ),
                    style: TextStyle(color: green, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            TextSpan(text: parts[i]),
          ],
        ],
      ),
    );
  }
}

// The dimmed screen with a rounded window over [hole].
class _Dim extends CustomPainter {
  const _Dim(this.hole, this.color);

  final Rect? hole;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final screen = Path()..addRect(Offset.zero & size);
    final hole = this.hole;
    final path = hole == null
        ? screen
        : Path.combine(
            PathOperation.difference,
            screen,
            Path()..addRRect(
              RRect.fromRectAndRadius(
                hole,
                Radius.circular(math.min(hole.shortestSide / 2, 28)),
              ),
            ),
          );
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_Dim oldDelegate) =>
      hole != oldDelegate.hole || color != oldDelegate.color;
}

// Swaps a step's words: the old ones fade out, then the new ones fade in,
// while the words' own height glides from the old to the new.
class _StepSwitcher extends StatefulWidget {
  const _StepSwitcher({required this.duration, required this.child});

  final Duration duration;
  // Keyed by the step.
  final Widget child;

  @override
  State<_StepSwitcher> createState() => _StepSwitcherState();
}

class _StepSwitcherState extends State<_StepSwitcher>
    with SingleTickerProviderStateMixin {
  // The old words are mostly gone before the new ones come in, with a short
  // overlap, so the card is never empty.
  static const Curve wordsOut = Interval(0, 0.55);
  static const Curve wordsIn = Interval(0.45, 1);

  // The current words' height, as last laid out.
  double? _height;
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: 1,
  );
  late final Animation<double> _glide = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeInOutCubic,
  );
  late final Animation<double> _oldOut = ReverseAnimation(
    CurvedAnimation(parent: _controller, curve: wordsOut),
  );
  late final Animation<double> _newIn = CurvedAnimation(
    parent: _controller,
    curve: wordsIn,
  );
  Widget? _old;
  double? _from;

  @override
  void didUpdateWidget(_StepSwitcher old) {
    super.didUpdateWidget(old);
    _controller.duration = widget.duration;
    if (widget.child.key == old.child.key) return;
    if (widget.duration == Duration.zero) {
      _old = null;
      _from = null;
      _controller.value = 1;
      return;
    }
    _from = _height;
    _old = old.child;
    _controller.forward(from: 0).whenComplete(() {
      if (mounted) setState(() => _old = null);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final old = _old;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => _GlideBox(
        from: old == null ? null : _from,
        progress: _glide.value,
        onLaidOut: (height) => _height = height,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            if (old != null)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: ExcludeSemantics(
                  child: FadeTransition(opacity: _oldOut, child: old),
                ),
              ),
            FadeTransition(
              opacity: old == null ? kAlwaysCompleteAnimation : _newIn,
              child: widget.child,
            ),
          ],
        ),
      ),
    );
  }
}

// Its child at full size, but as tall as [progress] of the way from [from]
// to the child's own height, clipped to that.
class _GlideBox extends SingleChildRenderObjectWidget {
  const _GlideBox({
    required this.from,
    required this.progress,
    required this.onLaidOut,
    super.child,
  });

  final double? from;
  final double progress;
  // Told the child's own height after each layout.
  final ValueChanged<double> onLaidOut;

  @override
  _RenderGlideBox createRenderObject(BuildContext context) =>
      _RenderGlideBox(from, progress, onLaidOut);

  @override
  void updateRenderObject(BuildContext context, _RenderGlideBox box) {
    box
      ..from = from
      ..progress = progress
      ..onLaidOut = onLaidOut;
  }
}

class _RenderGlideBox extends RenderProxyBox {
  _RenderGlideBox(this._from, this._progress, this.onLaidOut);

  ValueChanged<double> onLaidOut;

  double? _from;
  set from(double? value) {
    if (value == _from) return;
    _from = value;
    markNeedsLayout();
  }

  double _progress;
  set progress(double value) {
    if (value == _progress) return;
    _progress = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final child = this.child!;
    child.layout(constraints.loosen(), parentUsesSize: true);
    onLaidOut(child.size.height);
    final from = _from;
    final height = from == null || _progress >= 1
        ? child.size.height
        : from + (child.size.height - from) * _progress;
    size = constraints.constrain(Size(child.size.width, height));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_from == null) {
      super.paint(context, offset);
      return;
    }
    context.pushClipRect(
      needsCompositing,
      offset,
      Offset.zero & size,
      super.paint,
    );
  }
}
