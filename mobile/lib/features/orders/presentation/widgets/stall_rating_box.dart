import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/failure_snack_bar.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../../core/widgets/sheet_heading.dart';
import '../../../notifications/presentation/providers/notifications_controller.dart';
import '../../../seller_profile/presentation/widgets/stall_rating.dart';
import '../../data/order_repository.dart';
import 'fold_switcher.dart';
import 'order_card.dart';
import 'order_text.dart';

const int maxStars = 5;

// A collected visit shows its rating while it can still be given or
// changed, and its stars afterwards.
bool showsStallRating({
  required int? rating,
  required DateTime? rateUntil,
  required DateTime now,
}) => rating != null || (rateUntil != null && now.isBefore(rateUntil));

// Five stars, [value] of them filled. With [onPick] each star is a button.
// [padded] stars keep the buttons' size even while they can't be tapped, so
// the row never changes size.
class RatingStars extends StatelessWidget {
  const RatingStars({
    super.key,
    required this.value,
    this.size = 36,
    this.onPick,
    this.padded = true,
  });

  final int? value;
  final double size;
  final ValueChanged<int>? onPick;
  final bool padded;

  @override
  Widget build(BuildContext context) {
    final filled = value ?? 0;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final pick = onPick;
    // Stars grow with the text size, up to what fits five in a row.
    final scaled = MediaQuery.textScalerOf(context).scale(size);
    return LayoutBuilder(
      builder: (context, box) {
        final fits = box.maxWidth.isFinite
            ? box.maxWidth / maxStars / 1.3
            : scaled;
        final starSize = scaled < fits ? scaled : fits;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var star = 1; star <= maxStars; star++)
              _Star(
                key: ValueKey('rating-star-$star'),
                filled: star <= filled,
                size: starSize,
                animate: !reduceMotion,
                label: pick == null
                    ? null
                    : '$star ${star == 1 ? 'star' : 'stars'}',
                selected: star == value,
                padded: padded,
                onTap: pick == null ? null : () => pick(star),
              ),
          ],
        );
      },
    );
  }
}

class _Star extends StatelessWidget {
  const _Star({
    super.key,
    required this.filled,
    required this.size,
    required this.animate,
    required this.selected,
    required this.padded,
    this.label,
    this.onTap,
  });

  final bool filled;
  final double size;
  final bool animate;
  final bool selected;
  final bool padded;
  final String? label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final star = AnimatedSwitcher(
      duration: animate ? const Duration(milliseconds: 200) : Duration.zero,
      child: Icon(
        filled ? Icons.star_rounded : Icons.star_outline_rounded,
        key: ValueKey(filled),
        size: size,
        color: filled ? ratingStarColor : AppColors.textMuted,
      ),
    );
    // A tappable star is at least 48 dp across.
    final pad = size * 0.15 > (48 - size) / 2 ? size * 0.15 : (48 - size) / 2;
    final icon = padded
        ? Padding(padding: EdgeInsets.all(pad), child: star)
        : star;
    final tap = onTap;
    if (tap == null) return ExcludeSemantics(child: icon);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: InkResponse(onTap: tap, radius: size * 0.75, child: icon),
    );
  }
}

// "Rate Your Order": the customer picks 1 to 5 stars, then submits them. A
// rating is given once, within [rateUntil], and can't be changed after.
class StallRatingBox extends StatefulWidget {
  const StallRatingBox({
    super.key,
    required this.orderId,
    required this.stallName,
    required this.rating,
    required this.rateUntil,
    this.onRated,
    this.framed = true,
  });

  final String orderId;
  final String stallName;
  final int? rating;
  final DateTime? rateUntil;
  final ValueChanged<RatingResult>? onRated;
  // Inside a sheet it has no card of its own.
  final bool framed;

  @override
  State<StallRatingBox> createState() => _StallRatingBoxState();
}

class _StallRatingBoxState extends State<StallRatingBox> {
  late int? _given = widget.rating;
  int? _picked;
  bool _saving = false;

  @override
  void didUpdateWidget(StallRatingBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.rating != null) _given = widget.rating;
  }

  void _pick(int stars) {
    if (!_saving) setState(() => _picked = stars);
  }

  Future<void> _submit() async {
    final stars = _picked;
    if (stars == null || _saving) return;
    setState(() => _saving = true);
    try {
      final result = await context.read<OrderRepository>().rateOrder(
        widget.orderId,
        stars,
      );
      if (!mounted) return;
      setState(() {
        _given = result.rating;
        _saving = false;
      });
      final reminders = context.read<NotificationsController?>();
      if (reminders != null) unawaited(reminders.syncReminders());
      widget.onRated?.call(result);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showFailureSnackBar(
        context,
        what: "Couldn't save your rating.",
        reason: e.message,
        onRetry: _submit,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final now = DateTime.now();
    final until = widget.rateUntil;
    final given = _given;
    final open = given == null && until != null && now.isBefore(until);
    final question = given == null
        ? 'How was ${widget.stallName}?'
        : 'You rated ${widget.stallName} $given out of $maxStars.';
    final hint = given != null
        ? 'Thanks for your rating.'
        : open
        ? keepTimes(
            'Tap a star, then Submit Rating. You can rate until '
            '${orderPlacedLabel(context, until, now: now)}.',
          )
        : 'Ratings can only be given for 3 days after collection.';
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.framed)
          Semantics(
            header: true,
            child: Text('Rate Your Order', style: theme.textTheme.titleSmall),
          )
        else
          SheetHeading(
            'Rate Your Order',
            key: const ValueKey('rate-sheet-heading'),
            padding: EdgeInsets.zero,
          ),
        const SizedBox(height: AppSpacing.xs),
        _SwapText(
          key: const ValueKey('rating-question'),
          text: question,
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: AppSpacing.sm),
        Center(
          child: RatingStars(
            value: given ?? _picked,
            onPick: open ? _pick : null,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        _SwapText(key: const ValueKey('rating-hint'), text: hint, style: muted),
        // Greyed until a star is picked; it folds away once submitted.
        FoldSwitcher(
          child: open
              ? Padding(
                  key: const ValueKey('rating-submit-shown'),
                  padding: const EdgeInsets.only(top: AppSpacing.md),
                  child: FilledButton(
                    key: const ValueKey('rating-submit'),
                    // Greyed but still easy to read before a star is picked.
                    style: FilledButton.styleFrom(
                      disabledBackgroundColor: colors.surfaceContainerHighest,
                      disabledForegroundColor: colors.onSurfaceVariant,
                    ),
                    onPressed: _saving || _picked == null ? null : _submit,
                    child: const Text(
                      'Submit Rating',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : const SizedBox(
                  key: ValueKey('rating-submit-none'),
                  width: double.infinity,
                ),
        ),
      ],
    );
    if (!widget.framed) return content;
    return Container(
      key: const ValueKey('stall-rating-box'),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: content,
    );
  }
}

// New words fold in as the old ones fold away, clipped, so the height
// glides.
class _SwapText extends StatelessWidget {
  const _SwapText({super.key, required this.text, this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: FoldSwitcher(
      // Full width, so short words start on the left like long ones.
      child: SizedBox(
        key: ValueKey(text),
        width: double.infinity,
        child: Text(text, style: style),
      ),
    ),
  );
}

// Opens the stars for a visit over the nav bar. It closes once the rating
// is submitted, and the page underneath reloads to show it.
Future<void> showRateStallSheet(
  BuildContext context, {
  required String orderId,
  required String stallName,
  required int? rating,
  required DateTime? rateUntil,
  ValueChanged<RatingResult>? onRated,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: ScrollEdgeFade(
        maskKey: const ValueKey('rate-sheet-fade'),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            0,
            AppSpacing.lg,
            AppSpacing.md,
          ),
          child: StallRatingBox(
            key: const ValueKey('rate-sheet-box'),
            orderId: orderId,
            stallName: stallName,
            rating: rating,
            rateUntil: rateUntil,
            onRated: (result) {
              onRated?.call(result);
              Navigator.of(sheetContext).pop();
            },
            framed: false,
          ),
        ),
      ),
    ),
  );
}

// A slim tab in the top-left corner of a My Orders card photo, shaped to the
// photo's corner, asking for the stars until the order is rated. It stays
// short so it clears the middle of the photo, where a placeholder icon sits.
class RateRibbon extends StatelessWidget {
  const RateRibbon({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ribbon = DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.page,
        border: Border.all(color: ratingStarColor),
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(AppRadius.md),
          bottomRight: Radius.circular(AppRadius.md),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: 2,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.star_outline_rounded,
              size: 14,
              color: ratingStarColor,
            ),
            const SizedBox(width: 2),
            Text(
              'Rate',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: ratingStarColor,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
    return Align(
      alignment: Alignment.centerLeft,
      heightFactor: 1,
      child: Semantics(
        button: true,
        label: 'Rate your order',
        excludeSemantics: true,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.15,
            child: FittedBox(fit: BoxFit.scaleDown, child: ribbon),
          ),
        ),
      ),
    );
  }
}

// On a My Orders card, once rated: a line like the card's other lines, the
// star and the stars given.
class CardRatingLine extends StatelessWidget {
  const CardRatingLine({super.key, required this.rating});

  final int rating;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Semantics(
        label: 'You rated $rating out of $maxStars',
        excludeSemantics: true,
        child: Row(
          children: [
            Icon(
              Icons.star_rounded,
              size: LargeText.icon(context, 16),
              color: ratingStarColor,
            ),
            SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
            Text(
              '$rating/$maxStars',
              key: const ValueKey('card-rating-value'),
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: AppColors.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}
