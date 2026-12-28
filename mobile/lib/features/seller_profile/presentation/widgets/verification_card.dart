import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/first_line_icon.dart';
import '../../../../core/widgets/info_box.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../../core/widgets/sheet_heading.dart';
import '../../domain/verification.dart';
import '../../../../core/widgets/dialog_buttons.dart';

// The vendor's own verification status on My Profile, with what it means.
// The first time a vendor sees a new verification, the seal plays once.
class VerificationCard extends StatefulWidget {
  const VerificationCard({
    super.key,
    required this.status,
    this.reason,
    this.reasonCode,
    this.changedAt,
    this.onEdit,
    this.onReverify,
    this.fadeFrom,
  });

  // What the card fades in over the first time it shows, such as the
  // placeholder that held its place while the profile loaded.
  final Widget? fadeFrom;
  final VerificationStatus status;
  final String? reason;
  final String? reasonCode;
  final String? changedAt;
  // In the explanation of a stall that isn't verified: open Vendor Details,
  // or ask to be re-verified without changing anything.
  final VoidCallback? onEdit;
  final VoidCallback? onReverify;

  @override
  State<VerificationCard> createState() => _VerificationCardState();
}

class _VerificationCardState extends State<VerificationCard> {
  bool _celebrate = false;
  String? _checked;
  // What an open "What does this mean?" sheet shows, kept in step with the card.
  late final _facts = ValueNotifier(_currentFacts);

  VerificationFacts get _currentFacts =>
      VerificationFacts(widget.status, widget.reason ?? '', widget.reasonCode);

  @override
  void initState() {
    super.initState();
    _checkCelebration();
  }

  @override
  void dispose() {
    _facts.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(VerificationCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // After this frame: changing it now would rebuild the sheet mid-build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _facts.value = _currentFacts;
    });
    if (oldWidget.status != widget.status ||
        oldWidget.changedAt != widget.changedAt) {
      _checkCelebration();
    }
  }

  // Each verification is told apart by when it happened.
  String get _key => 'verified:${widget.changedAt ?? ''}';

  Future<void> _checkCelebration() async {
    if (widget.status != VerificationStatus.verified || _checked == _key) {
      return;
    }
    final key = _key;
    _checked = key;
    final store =
        context.read<VerificationSeenStore?>() ??
        const SecureVerificationSeenStore();
    try {
      final seen = await store.read();
      if (seen == key || !mounted) return;
      await store.write(key);
      if (mounted) setState(() => _celebrate = true);
    } on Object {
      // No phone storage (or it failed): show the seal without the animation.
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final (title, short, background, foreground) = switch (widget.status) {
      VerificationStatus.verified => (
        VerificationText.verifiedTitle,
        VerificationText.verifiedShort,
        AppColors.primaryPale,
        AppColors.primary,
      ),
      VerificationStatus.waiting => (
        VerificationText.waitingTitle,
        VerificationText.waitingShort,
        AppColors.endingSoonPale,
        AppColors.endingSoon,
      ),
      VerificationStatus.rejected => (
        VerificationText.rejectedTitle,
        canFixByEditing(widget.reasonCode)
            ? VerificationText.rejectedShort
            : VerificationText.mistakeShort,
        AppColors.lowStockPale,
        AppColors.lowStock,
      ),
    };
    final reason = widget.reason ?? '';
    final stacked = MediaQuery.textScalerOf(context).scale(1) >= 1.3;

    // The card eases in when it appears, and a new status fades in over the
    // old one.
    return CardEntrance(
      from: widget.fadeFrom,
      child: Semantics(
        key: ValueKey(widget.status),
        container: true,
        label: 'Verification',
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(
            InfoBox.padding,
            InfoBox.padding,
            InfoBox.padding,
            0,
          ),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          // At large text the icon sits above the words, so a long title
          // like "Waiting for Verification" never breaks inside a word.
          child: Flex(
            direction: stacked ? Axis.vertical : Axis.horizontal,
            mainAxisSize: stacked ? MainAxisSize.min : MainAxisSize.max,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox.square(
                dimension: LargeText.icon(context, 40),
                child: Center(
                  child: switch (widget.status) {
                    VerificationStatus.verified => VerifiedSeal(
                      key: ValueKey(_celebrate),
                      size: LargeText.icon(context, 36),
                      celebrate: _celebrate,
                    ),
                    VerificationStatus.waiting => StatusIcon(
                      key: const ValueKey(VerificationStatus.waiting),
                      icon: Icons.hourglass_top_rounded,
                      color: foreground,
                      size: LargeText.icon(context, 30),
                    ),
                    VerificationStatus.rejected => StatusIcon(
                      key: const ValueKey(VerificationStatus.rejected),
                      icon: Icons.info_outline,
                      color: foreground,
                      size: LargeText.icon(context, 30),
                    ),
                  },
                ),
              ),
              const SizedBox(width: AppSpacing.md, height: AppSpacing.sm),
              Flexible(
                flex: stacked ? 0 : 1,
                fit: FlexFit.tight,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: textTheme.titleMedium?.copyWith(
                        color: foreground,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    if (widget.status == VerificationStatus.rejected &&
                        reason.isNotEmpty)
                      Text(
                        'Reason: $reason',
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    Text(short, style: textTheme.bodyMedium),
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: foreground,
                        overlayColor: Colors.transparent,
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(48, 48),
                        alignment: Alignment.centerLeft,
                      ),
                      onPressed: () => showVerificationDetails(
                        context,
                        status: widget.status,
                        reason: reason,
                        reasonCode: widget.reasonCode,
                        live: _facts,
                        onEdit: widget.onEdit,
                        onReverify: widget.onReverify,
                      ),
                      child: const Text(
                        VerificationText.moreLabel,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Holds the card's place on My Profile while the profile loads, so the
// details below don't jump down when the status arrives. Its grey bars are
// hidden text in the card's own styles, so they match its line heights at
// any text size.
class VerificationCardPlaceholder extends StatelessWidget {
  const VerificationCardPlaceholder({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    Widget bar(String text, TextStyle? style) => DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.unlisted,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        maxLines: 1,
        style: style?.copyWith(color: Colors.transparent),
      ),
    );

    return Semantics(
      container: true,
      label: 'Loading verification',
      child: ExcludeSemantics(
        child: Container(
          key: const ValueKey('verification-placeholder'),
          padding: const EdgeInsets.fromLTRB(
            InfoBox.padding,
            InfoBox.padding,
            InfoBox.padding,
            0,
          ),
          decoration: BoxDecoration(
            color: AppColors.field,
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox.square(
                dimension: 40,
                child: Center(
                  child: CircleAvatar(
                    radius: 15,
                    backgroundColor: AppColors.unlisted,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    bar(
                      VerificationText.waitingTitle,
                      textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    bar('Customers see a green badge', textTheme.bodyMedium),
                    // Where "What does this mean?" goes.
                    const SizedBox(height: 40),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Fades the card in. When it replaces something, the placeholder ([from]) or
// the card in its old status (a [child] with a new key), that fades out
// underneath at the same time, so the two blend and no grey edge or empty gap
// shows. Shown from nothing, it also rises 8 px; with animations turned off on
// the phone it only fades.
// The fade starts once the new card's first (hidden) frame has been drawn:
// that frame can be slow, since it builds the card and often a new photo, and
// timing from it let the whole fade pass unseen so the card popped in.
class CardEntrance extends StatefulWidget {
  const CardEntrance({super.key, required this.child, this.from, this.onDone});

  final Widget child;
  final Widget? from;
  // Called each time the card is fully in.
  final VoidCallback? onDone;

  static const duration = Duration(milliseconds: 350);

  @override
  State<CardEntrance> createState() => _CardEntranceState();
}

class _CardEntranceState extends State<CardEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: CardEntrance.duration,
  );
  late final Animation<double> _t = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );
  Widget? _previous;
  late bool _rise;

  @override
  void initState() {
    super.initState();
    _previous = widget.from;
    _rise = widget.from == null;
    _start();
  }

  @override
  void didUpdateWidget(CardEntrance oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!Widget.canUpdate(oldWidget.child, widget.child)) {
      _previous = oldWidget.child;
      _rise = false;
      _controller.value = 0;
      _start();
    }
  }

  void _start() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _controller.forward(from: 0).then((_) {
        if (!mounted) return;
        setState(() => _previous = null);
        widget.onDone?.call();
      });
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  // Keeps each card's state while it moves between the two layers.
  static Key _layerKey(Widget child) =>
      ValueKey<Object>(child.key ?? child.runtimeType);

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final previous = _previous;
    return AnimatedBuilder(
      animation: _t,
      builder: (context, _) {
        final t = _t.value;
        return Stack(
          alignment: Alignment.topCenter,
          children: [
            if (previous != null)
              KeyedSubtree(
                key: _layerKey(previous),
                child: IgnorePointer(
                  child: ExcludeSemantics(
                    child: Opacity(opacity: 1 - t, child: previous),
                  ),
                ),
              ),
            KeyedSubtree(
              key: _layerKey(widget.child),
              child: Opacity(
                opacity: t,
                child: Transform.translate(
                  offset: Offset(0, _rise && !reduced ? 8 * (1 - t) : 0),
                  child: widget.child,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

// The full explanation behind "What does this mean?". For a stall that isn't
// verified it also holds what to do next: Edit Details (when editing can fix
// the reason) and Re-verify. Each closes the sheet first, and only runs once
// the sheet has slid fully away, so the next page or question doesn't open
// over a sheet that is still moving.
// With [live], the sheet follows the stall while open: a decision that arrives
// meanwhile changes the words and buttons, like the card under it.
Future<void> showVerificationDetails(
  BuildContext context, {
  required VerificationStatus status,
  String reason = '',
  String? reasonCode,
  ValueListenable<VerificationFacts>? live,
  VoidCallback? onEdit,
  VoidCallback? onReverify,
}) async {
  // Over the whole screen, so the tab bar is hidden behind it.
  final navigator = Navigator.of(context, rootNavigator: true);
  final localizations = MaterialLocalizations.of(context);
  final route = ModalBottomSheetRoute<_NextStep>(
    capturedThemes: InheritedTheme.capture(
      from: context,
      to: navigator.context,
    ),
    barrierLabel: localizations.scrimLabel,
    barrierOnTapHint: localizations.scrimOnTapHint(
      localizations.bottomSheetLabel,
    ),
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => live == null
        ? _detailsBody(
            context,
            VerificationFacts(status, reason, reasonCode),
            onEdit: onEdit,
            onReverify: onReverify,
          )
        : ValueListenableBuilder<VerificationFacts>(
            valueListenable: live,
            builder: (context, facts, _) => _detailsBody(
              context,
              facts,
              onEdit: onEdit,
              onReverify: onReverify,
            ),
          ),
  );
  unawaited(navigator.push(route));
  // `completed` waits for the closing slide, unlike the value from push.
  final next = await route.completed;
  switch (next) {
    case _NextStep.edit:
      onEdit?.call();
    case _NextStep.reverify:
      onReverify?.call();
    case null:
      break;
  }
}

// What the details sheet needs to know about the stall.
class VerificationFacts {
  const VerificationFacts(this.status, this.reason, this.reasonCode);

  final VerificationStatus status;
  final String reason;
  final String? reasonCode;

  @override
  bool operator ==(Object other) =>
      other is VerificationFacts &&
      other.status == status &&
      other.reason == reason &&
      other.reasonCode == reasonCode;

  @override
  int get hashCode => Object.hash(status, reason, reasonCode);
}

Widget _detailsBody(
  BuildContext context,
  VerificationFacts facts, {
  VoidCallback? onEdit,
  VoidCallback? onReverify,
}) {
  final status = facts.status;
  final reason = facts.reason;
  final editable = canFixByEditing(facts.reasonCode);
  final textTheme = Theme.of(context).textTheme;
  final (title, paragraphs) = switch (status) {
    VerificationStatus.verified => (
      VerificationText.verifiedTitle,
      [VerificationText.verifiedBody, VerificationText.verifiedLimits],
    ),
    VerificationStatus.waiting => (
      VerificationText.waitingTitle,
      [VerificationText.waitingBody],
    ),
    VerificationStatus.rejected => (
      VerificationText.rejectedTitle,
      [
        if (reason.isNotEmpty) 'Reason: $reason',
        editable ? VerificationText.rejectedBody : VerificationText.mistakeBody,
      ],
    ),
  };
  return SafeArea(
    child: ScrollEdgeFade(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          0,
          AppSpacing.lg,
          AppSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetHeading(title, padding: EdgeInsets.zero),
            for (final text in [
              ...paragraphs,
              VerificationText.recheckNote,
            ]) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(text, style: textTheme.bodyMedium),
            ],
            const SizedBox(height: AppSpacing.lg),
            if (status == VerificationStatus.rejected) ...[
              if (editable && onEdit != null) ...[
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).pop(_NextStep.edit),
                  icon: LargeText.buttonLead(
                    context,
                    const Icon(Icons.edit_outlined),
                  ),
                  label: const Text(
                    VerificationText.editLabel,
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              if (onReverify != null) ...[
                editable
                    ? OutlinedButton.icon(
                        onPressed: () =>
                            Navigator.of(context).pop(_NextStep.reverify),
                        icon: LargeText.buttonLead(
                          context,
                          const Icon(Icons.refresh),
                        ),
                        label: const Text(
                          VerificationText.reverifyLabel,
                          textAlign: TextAlign.center,
                        ),
                      )
                    : FilledButton.icon(
                        onPressed: () =>
                            Navigator.of(context).pop(_NextStep.reverify),
                        icon: LargeText.buttonLead(
                          context,
                          const Icon(Icons.refresh),
                        ),
                        label: const Text(
                          VerificationText.reverifyLabel,
                          textAlign: TextAlign.center,
                        ),
                      ),
                const SizedBox(height: AppSpacing.sm),
              ],
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Close', textAlign: TextAlign.center),
              ),
            ] else
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Got It', textAlign: TextAlign.center),
              ),
          ],
        ),
      ),
    ),
  );
}

enum _NextStep { edit, reverify }

// On Stall Details for a verified stall: what an edit to the checked details
// does to the badge.
class BadgeReviewNote extends StatelessWidget {
  const BadgeReviewNote({super.key});

  @override
  Widget build(BuildContext context) {
    final seal = LargeText.icon(context, 20);
    final line = FirstLineIcon.lineHeight(
      context,
      Theme.of(context).textTheme.bodyMedium,
    );
    return InfoBox(
      key: const ValueKey('badge-review-note'),
      icon: null,
      tone: InfoTone.success,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: line > seal ? line : seal,
            child: Center(widthFactor: 1, child: VerifiedSeal(size: seal)),
          ),
          SizedBox(width: LargeText.gap(context, AppSpacing.sm + 2)),
          const Expanded(child: Text(VerificationText.reviewNote)),
        ],
      ),
    );
  }
}

// Asked before a verified vendor saves a new stall name, contact number,
// pickup address or pin. Returns false to cancel.
// It takes the badge away, so its action is red, like the app's other
// destructive steps.
Future<bool> confirmBadgeChange(BuildContext context) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      titlePadding: dialogTitlePadding(context),
      contentPadding: dialogContentPadding(context),
      title: const Text(VerificationText.badgeChangeTitle),
      content: const ScrollEdgeFade(
        child: SingleChildScrollView(
          child: Text(VerificationText.badgeChangeBody),
        ),
      ),
      actions: dialogActions(
        context,
        secondary: TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel', textAlign: TextAlign.center),
        ),
        primary: FilledButton(
          style: AppButtonStyles.dangerFilled(context),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Save Changes', textAlign: TextAlign.center),
        ),
      ),
    ),
  );
  return confirmed ?? false;
}

// The hourglass and info icons ease in when a status is first shown or
// changes; with animations turned off on the phone they only fade.
class StatusIcon extends StatelessWidget {
  const StatusIcon({
    super.key,
    required this.icon,
    required this.color,
    this.size = 30,
  });

  final IconData icon;
  final Color color;
  final double size;

  static const duration = Duration(milliseconds: 450);

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: reduced ? VerifiedSeal.fadeDuration : duration,
      builder: (context, t, child) => Opacity(
        opacity: Curves.easeOut.transform(t),
        child: Transform.scale(
          scale: reduced ? 1 : 0.6 + 0.4 * Curves.easeOutBack.transform(t),
          child: child,
        ),
      ),
      child: Icon(icon, color: color, size: size),
    );
  }
}

// The green Verified seal. With [celebrate] it pops in, draws its tick and
// sends out one ring; with animations turned off on the phone it fades in.
class VerifiedSeal extends StatefulWidget {
  const VerifiedSeal({super.key, this.size = 24, this.celebrate = false});

  final double size;
  final bool celebrate;

  static const duration = Duration(milliseconds: 1400);
  static const fadeDuration = Duration(milliseconds: 400);

  @override
  State<VerifiedSeal> createState() => _VerifiedSealState();
}

class _VerifiedSealState extends State<VerifiedSeal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: VerifiedSeal.duration,
    value: widget.celebrate ? 0 : 1,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget.celebrate || _started) return;
    _started = true;
    // Reduced motion: a plain, smooth fade instead of the pop and ring.
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.duration = VerifiedSeal.fadeDuration;
    }
    unawaited(_controller.forward());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: 'Verified Stall',
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value;
          if (reduced) {
            return Opacity(
              opacity: Curves.easeOut.transform(t),
              child: _paint(1, 0),
            );
          }
          final pop = Curves.elasticOut.transform(_interval(t, 0, 0.55));
          final tick = Curves.easeOutCubic.transform(_interval(t, 0.3, 0.7));
          final ring = Curves.easeOut.transform(_interval(t, 0.45, 1));
          return Transform.scale(scale: pop, child: _paint(tick, ring));
        },
      ),
    );
  }

  Widget _paint(double tick, double ring) => CustomPaint(
    size: Size.square(widget.size),
    painter: _SealPainter(tick: tick, ring: widget.celebrate ? ring : 0),
  );

  static double _interval(double t, double begin, double end) =>
      ((t - begin) / (end - begin)).clamp(0.0, 1.0);
}

class _SealPainter extends CustomPainter {
  const _SealPainter({required this.tick, required this.ring});

  final double tick;
  final double ring;

  static const _points = 12;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;

    if (ring > 0 && ring < 1) {
      canvas.drawCircle(
        center,
        radius * (0.9 + 0.7 * ring),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = radius * 0.12
          ..color = AppColors.brand.withValues(alpha: 0.5 * (1 - ring)),
      );
    }

    // A scalloped seal: points alternating between two radii.
    final seal = Path();
    for (var i = 0; i < _points * 2; i++) {
      final angle = -math.pi / 2 + i * math.pi / _points;
      final r = i.isEven ? radius * 0.98 : radius * 0.82;
      final point = center + Offset(math.cos(angle), math.sin(angle)) * r;
      i == 0
          ? seal.moveTo(point.dx, point.dy)
          : seal.lineTo(point.dx, point.dy);
    }
    seal.close();
    canvas.drawPath(
      seal,
      Paint()
        ..color = AppColors.primary
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.fill,
    );

    if (tick <= 0) return;
    final check = Path()
      ..moveTo(center.dx - radius * 0.36, center.dy + radius * 0.02)
      ..lineTo(center.dx - radius * 0.1, center.dy + radius * 0.28)
      ..lineTo(center.dx + radius * 0.38, center.dy - radius * 0.24);
    final metric = check.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * tick),
      Paint()
        ..color = AppColors.onBrand
        ..style = PaintingStyle.stroke
        ..strokeWidth = radius * 0.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_SealPainter old) => old.tick != tick || old.ring != ring;
}
