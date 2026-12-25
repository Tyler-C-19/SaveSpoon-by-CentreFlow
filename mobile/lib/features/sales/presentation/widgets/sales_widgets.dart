import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/utils/money_format.dart';
import '../../../../core/widgets/page_messages.dart';

import '../../../vendor_orders/presentation/widgets/vendor_layout.dart';
import '../../domain/sales_summary.dart';

// The pieces Vendor Home and Sales History share.

class SalesFigure {
  const SalesFigure(
    this.icon,
    this.label,
    this.amount,
    this.format, {
    this.key,
    this.spoken,
  });

  final IconData icon;
  final String label;
  final double amount;
  final String Function(double amount) format;
  final String? key;
  // What TalkBack reads when [format] shortens the amount.
  final String Function(double amount)? spoken;
}

// "12,840".
String countLabel(double count) => formatCount(count.round());

// A short sales figure ("RM 1.3M") is read out in full.
String salesSpoken(double amount) => formatMoney(amount);

// The four figures of a period: Sales, Items Sold, Total Orders and Collected.
List<SalesFigure> periodFigures(SalesSummary summary) => [
  SalesFigure(
    Icons.payments_outlined,
    'Sales',
    summary.sales,
    salesMoneyLabel,
    key: 'sales',
    spoken: salesSpoken,
  ),
  SalesFigure(
    Icons.lunch_dining_outlined,
    'Items Sold',
    summary.itemsSold.toDouble(),
    countLabel,
    key: 'items-sold',
  ),
  SalesFigure(
    Icons.receipt_long_outlined,
    'Total Orders',
    summary.orders.toDouble(),
    countLabel,
    key: 'orders',
  ),
  SalesFigure(
    Icons.task_alt,
    'Collected',
    summary.collected.toDouble(),
    countLabel,
    key: 'collected',
  ),
];

// A figure that rolls to a new value, from below when it goes up and from
// above when it goes down (see [RollingLabel]). The first value shows as it
// is.
class RollingFigure extends StatefulWidget {
  const RollingFigure(
    this.amount, {
    super.key,
    required this.format,
    this.textKey,
    this.style,
    this.spoken,
  });

  static const Duration duration = Duration(milliseconds: 500);

  final double amount;
  final String Function(double amount) format;
  final Key? textKey;
  final TextStyle? style;
  final String Function(double amount)? spoken;

  @override
  State<RollingFigure> createState() => _RollingFigureState();
}

class _RollingFigureState extends State<RollingFigure> {
  bool _rising = true;

  @override
  void didUpdateWidget(RollingFigure old) {
    super.didUpdateWidget(old);
    if (widget.amount != old.amount) _rising = widget.amount > old.amount;
  }

  @override
  Widget build(BuildContext context) => RollingLabel(
    widget.format(widget.amount),
    rising: _rising,
    oneLine: true,
    textKey: widget.textKey,
    semanticsLabel: widget.spoken?.call(widget.amount),
    // Digits of equal width, so the shared start keeps its place.
    style: (widget.style ?? const TextStyle()).copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
  );
}

// Text that rolls when it changes: the old text slides out and fades as the
// new text slides in, up when [rising], else down. On one line, the start
// both share, such as "RM ", stays put and only the rest rolls.
class RollingLabel extends StatefulWidget {
  const RollingLabel(
    this.text, {
    super.key,
    this.rising = true,
    this.oneLine = false,
    this.textKey,
    this.style,
    this.semanticsLabel,
  });

  final String text;
  final bool rising;
  final bool oneLine;
  final Key? textKey;
  final TextStyle? style;
  final String? semanticsLabel;

  @override
  State<RollingLabel> createState() => _RollingLabelState();
}

class _RollingLabelState extends State<RollingLabel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: RollingFigure.duration,
    value: 1,
  );
  late String _text;
  String? _old;
  bool _rising = true;

  @override
  void initState() {
    super.initState();
    _text = widget.text;
  }

  @override
  void didUpdateWidget(RollingLabel old) {
    super.didUpdateWidget(old);
    if (widget.text == _text) return;
    _old = _text;
    _text = widget.text;
    _rising = widget.rising;
    if (MediaQuery.disableAnimationsOf(context)) {
      _old = null;
      _controller.value = 1;
    } else {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Wraps rather than cutting a figure that is wider than its space.
    final current = Text(
      _text,
      key: widget.textKey,
      style: widget.style,
      semanticsLabel: widget.semanticsLabel,
    );
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final old = _old;
        if (old == null || !_controller.isAnimating) return current;
        var same = 0;
        if (widget.oneLine) {
          while (same < old.length &&
              same < _text.length &&
              old[same] == _text[same]) {
            same++;
          }
        }
        return Stack(
          alignment: Alignment.centerLeft,
          children: [
            Opacity(opacity: 0, child: current),
            ExcludeSemantics(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (same > 0)
                    Text(
                      _text.substring(0, same),
                      maxLines: 1,
                      style: widget.style,
                    ),
                  Flexible(
                    child: widget.oneLine
                        ? _roll(
                            old.substring(same),
                            _text.substring(same),
                            _controller.value,
                          )
                        : _roll(old, _text, _controller.value),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _roll(String from, String to, double t) {
    final slide = Curves.easeOutCubic.transform(t);
    final away = _rising ? -1.0 : 1.0;
    final lines = widget.oneLine ? 1 : null;
    return ClipRect(
      child: Stack(
        children: [
          FractionalTranslation(
            translation: Offset(0, away * slide),
            child: Opacity(
              opacity: (1 - slide * 1.6).clamp(0.0, 1.0),
              child: Text(
                from,
                maxLines: lines,
                softWrap: lines == null,
                style: widget.style,
              ),
            ),
          ),
          FractionalTranslation(
            translation: Offset(0, -away * (1 - slide)),
            child: Opacity(
              opacity: ((slide - 0.2) / 0.8).clamp(0.0, 1.0),
              child: Text(
                to,
                maxLines: lines,
                softWrap: lines == null,
                style: widget.style,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// Figures two to a row; each row is as tall as its tallest tile, so large
// text grows the tiles instead of overflowing. Narrow screens and large text
// get one figure per row, so labels and amounts are never broken or shrunk.
class SalesFigureGrid extends StatelessWidget {
  const SalesFigureGrid({super.key, required this.figures});

  final List<SalesFigure> figures;

  static bool oneColumn(BuildContext context, double width) =>
      MediaQuery.textScalerOf(context).scale(1) >= 1.3 || width < 300;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) =>
          oneColumn(context, constraints.maxWidth)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, figure) in figures.indexed) ...[
                  if (index > 0) const SizedBox(height: AppSpacing.sm),
                  _FigureTile(figure: figure),
                ],
              ],
            )
          : _twoColumns(),
    );
  }

  Widget _twoColumns() {
    return Column(
      children: [
        for (var i = 0; i < figures.length; i += 2) ...[
          if (i > 0) const SizedBox(height: AppSpacing.sm),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _FigureTile(figure: figures[i])),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: i + 1 < figures.length
                      ? _FigureTile(figure: figures[i + 1])
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _FigureTile extends StatelessWidget {
  const _FigureTile({required this.figure});

  final SalesFigure figure;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.primaryPale,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconNote(
            icon: figure.icon,
            iconSize: 18,
            color: theme.colorScheme.primary,
            text: figure.label,
            // The usual grey is too faint on the pale green.
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          RollingFigure(
            figure.amount,
            format: figure.format,
            spoken: figure.spoken,
            textKey: figure.key == null
                ? null
                : ValueKey('figure-${figure.key}'),
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

// Shows [child]. When [contentKey] changes, the old content fades out, then
// the new content fades in while growing slightly into place, and the section
// resizes to it at the same time, so the two never show together. A change
// with the same key updates in place.
class SwapSection extends StatefulWidget {
  const SwapSection({super.key, required this.contentKey, required this.child});

  static const Duration fadeOut = Duration(milliseconds: 90);
  static const Duration fadeIn = Duration(milliseconds: 220);

  final Object contentKey;
  final Widget child;

  @override
  State<SwapSection> createState() => _SwapSectionState();
}

class _SwapSectionState extends State<SwapSection>
    with TickerProviderStateMixin {
  late final AnimationController _out = AnimationController(
    vsync: this,
    duration: SwapSection.fadeOut,
    value: 1,
  );
  late final AnimationController _in = AnimationController(
    vsync: this,
    duration: SwapSection.fadeIn,
    value: 1,
  );
  late Object _key;
  late Widget _child;
  double? _from;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _key = widget.contentKey;
    _child = widget.child;
  }

  @override
  void didUpdateWidget(SwapSection old) {
    super.didUpdateWidget(old);
    if (_closing) return;
    if (widget.contentKey == _key || MediaQuery.disableAnimationsOf(context)) {
      _key = widget.contentKey;
      _child = widget.child;
      return;
    }
    _swap();
  }

  Future<void> _swap() async {
    _closing = true;
    try {
      await _out.reverse().orCancel;
    } on TickerCanceled {
      return;
    }
    if (!mounted) return;
    setState(() {
      _closing = false;
      _from = context.size?.height;
      _key = widget.contentKey;
      _child = widget.child;
      _out.value = 1;
    });
    _in.forward(from: 0);
  }

  @override
  void dispose() {
    _out.dispose();
    _in.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([_out, _in]),
    builder: (context, child) {
      final shown = Curves.easeOut.transform(_in.value);
      return _HeightFrom(
        from: _in.isAnimating ? _from : null,
        progress: Curves.easeInOutCubic.transform(_in.value),
        child: Opacity(
          opacity: Curves.easeIn.transform(_out.value) * shown,
          child: Transform.scale(
            scale: 0.92 + 0.08 * shown,
            alignment: Alignment.topCenter,
            child: child,
          ),
        ),
      );
    },
    // New content starts fresh, so nothing in it rolls from the old values.
    child: KeyedSubtree(key: ValueKey(_key), child: _child),
  );
}

// Lays its child out at full height but takes a height between [from] and
// the child's, by [progress], clipping what doesn't fit. Without [from] it
// is as tall as its child.
class _HeightFrom extends SingleChildRenderObjectWidget {
  const _HeightFrom({required this.from, required this.progress, super.child});

  final double? from;
  final double progress;

  @override
  _RenderHeightFrom createRenderObject(BuildContext context) =>
      _RenderHeightFrom(from, progress);

  @override
  void updateRenderObject(BuildContext context, _RenderHeightFrom render) {
    render
      ..from = from
      ..progress = progress;
  }
}

class _RenderHeightFrom extends RenderProxyBox {
  _RenderHeightFrom(this._from, this._progress);

  double? _from;
  double _progress;

  set from(double? value) {
    if (value == _from) return;
    _from = value;
    markNeedsLayout();
  }

  set progress(double value) {
    if (value == _progress) return;
    _progress = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child.layout(
      constraints.copyWith(minHeight: 0, maxHeight: double.infinity),
      parentUsesSize: true,
    );
    final from = _from;
    final height = from == null
        ? child.size.height
        : from + (child.size.height - from) * _progress;
    size = constraints.constrain(Size(child.size.width, height));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    if (child.size.height <= size.height) {
      context.paintChild(child, offset);
      return;
    }
    layer = context.pushClipRect(
      needsCompositing,
      offset,
      Offset.zero & size,
      (context, offset) => context.paintChild(child, offset),
      oldLayer: layer as ClipRectLayer?,
    );
  }
}

// A section heading with an optional link on the right, e.g. "View All".
class SalesSectionTitle extends StatelessWidget {
  const SalesSectionTitle({
    super.key,
    required this.text,
    this.caption,
    this.action,
  });

  final String text;
  final String? caption;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                text,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (caption != null)
                Text(
                  caption!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.textMuted,
                  ),
                ),
            ],
          ),
        ),
        if (action != null) Flexible(child: action!),
      ],
    );
  }
}

// "Your Best Sellers": the items that sold most, most first. A row opens its
// listing while one with that name still exists.
class BestSellersCard extends StatelessWidget {
  const BestSellersCard({
    super.key,
    required this.items,
    this.title = 'Your Best Sellers',
    this.caption = 'Last 30 days',
    this.captionRising = true,
    this.limit = 3,
    this.onOpen,
    this.onViewAll,
    this.emptyText,
  });

  final List<BestSeller> items;
  final String title;
  final String? caption;
  // Which way a new caption rolls in.
  final bool captionRising;
  final int limit;
  final ValueChanged<BestSeller>? onOpen;
  // A full-width View All under the rows; in the heading, the button's
  // padding wouldn't line up with the card.
  final VoidCallback? onViewAll;
  // Shown when nothing has sold; null hides the card instead.
  final String? emptyText;

  @override
  Widget build(BuildContext context) {
    final shown = items.take(limit).toList();
    if (shown.isEmpty && emptyText == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Container(
      key: const ValueKey('best-sellers'),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: lineHeightOf(
                  context,
                  theme.textTheme.titleMedium,
                ).clamp(LargeText.icon(context, 22), double.infinity),
                child: Icon(
                  Icons.emoji_events_outlined,
                  size: LargeText.icon(context, 22),
                  color: AppColors.endingSoon,
                ),
              ),
              SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (caption != null)
                      RollingLabel(
                        caption!,
                        rising: captionRising,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
              // Large text may wrap the link rather than squeeze the title.
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          SwapSection(
            contentKey: [for (final item in shown) item.itemName].join('\n'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (shown.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.sm,
                    ),
                    child: Text(
                      emptyText!,
                      key: const ValueKey('best-sellers-empty'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  for (final (index, item) in shown.indexed)
                    _BestSellerRow(
                      rank: index + 1,
                      item: item,
                      // Every row looks and acts alike; one whose listing is
                      // gone says so.
                      onTap: onOpen == null
                          ? null
                          : item.listingId == null
                          ? () => PageMessages.show(
                              ScaffoldMessenger.of(context),
                              const SnackBar(
                                content: Text('This item is no longer listed.'),
                              ),
                            )
                          : () => onOpen!(item),
                    ),
                if (shown.isNotEmpty && onViewAll != null) ...[
                  const Divider(height: AppSpacing.md),
                  TextButton(
                    key: const ValueKey('best-sellers-view-all'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: onViewAll,
                    child: const Text('View All', textAlign: TextAlign.center),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BestSellerRow extends StatelessWidget {
  const _BestSellerRow({required this.rank, required this.item, this.onTap});

  final int rank;
  final BestSeller item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return InkWell(
      key: ValueKey('best-seller-$rank'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: Row(
            children: [
              Container(
                width: LargeText.icon(context, 28),
                height: LargeText.icon(context, 28),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: rank == 1 ? AppColors.endingSoonPale : AppColors.field,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '$rank',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: rank == 1 ? AppColors.endingSoon : colors.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              // The count sits under the name, so a long name or a big number
              // never squeezes the other.
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Long names differ at the end, so most show in full.
                    Text(
                      item.itemName,
                      maxLines: LargeText.isLarge(context) ? 4 : 3,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    RollingFigure(
                      item.sold.toDouble(),
                      format: (sold) => 'Sold ${sold.round()}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              if (onTap != null)
                Icon(
                  Icons.chevron_right,
                  size: LargeText.icon(context, 20),
                  color: AppColors.textMuted,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
