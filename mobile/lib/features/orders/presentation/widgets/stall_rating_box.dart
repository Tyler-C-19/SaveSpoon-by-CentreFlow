import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../seller_profile/presentation/widgets/stall_rating.dart';
import '../../data/order_repository.dart';
import 'fold_switcher.dart';
import 'order_card.dart';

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
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var star = 1; star <= maxStars; star++)
          _Star(
            key: ValueKey('rating-star-$star'),
            filled: star <= filled,
            size: size,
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
    final icon = padded
        ? Padding(padding: EdgeInsets.all(size * 0.15), child: star)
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
    final messenger = ScaffoldMessenger.of(context);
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
      widget.onRated?.call(result);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
        ? 'Tap a star, then Submit. You can rate until '
              '${orderPlacedLabel(context, until, now: now)}.'
        : 'Ratings can only be given for 3 days after collection.';
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: AppColors.textMuted,
    );

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Rate Your Order', style: theme.textTheme.titleSmall),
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
        // In a card it folds in once a star is picked; in a sheet it is
        // always there, greyed until then. It folds away once submitted.
        FoldSwitcher(
          child: open && (_picked != null || !widget.framed)
              ? Padding(
                  key: const ValueKey('rating-submit-shown'),
                  padding: const EdgeInsets.only(top: AppSpacing.md),
                  child: FilledButton(
                    key: const ValueKey('rating-submit'),
                    onPressed: _saving || _picked == null ? null : _submit,
                    child: const Text('Submit Rating'),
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

// New words cross-fade over the old ones in one place while the height
// glides, clipped to it, so there is never a second copy below.
class _SwapText extends StatelessWidget {
  const _SwapText({super.key, required this.text, this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final words = Text(text, key: ValueKey(text), style: style);
    if (MediaQuery.disableAnimationsOf(context)) return words;
    return ClipRect(
      child: AnimatedSize(
        duration: FoldSwitcher.duration,
        curve: Curves.easeInOut,
        alignment: Alignment.topLeft,
        child: AnimatedSwitcher(
          duration: FoldSwitcher.duration,
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.topLeft,
            clipBehavior: Clip.none,
            children: [
              for (final old in previous)
                Positioned(top: 0, left: 0, right: 0, child: old),
              ?current,
            ],
          ),
          child: words,
        ),
      ),
    );
  }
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
      child: Padding(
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
            const Icon(Icons.star_rounded, size: 16, color: ratingStarColor),
            const SizedBox(width: AppSpacing.xs),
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
