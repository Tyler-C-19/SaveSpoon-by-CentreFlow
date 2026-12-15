import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/order_group.dart';

// Today at a glance: three figures in a
// row (orders, money to collect, orders waiting to confirm), what to prepare
// on its own line, then Cancel All and Confirm All.
//
// The card has one fixed layout. Every line is always there and keeps its
// place whatever the numbers say, so the card never grows, shrinks or moves
// the orders below it, from no orders to many and back. Only text that
// changes moves: it rolls (the old text slides up and fades as the new one
// comes up from below). The full "To prepare" list opens in a sheet.
class TodaySummaryCard extends StatefulWidget {
  const TodaySummaryCard({
    super.key,
    required this.summary,
    required this.onConfirmAll,
    required this.onCancelAll,
    this.onShowPrepare,
    this.busy = false,
    this.animate = true,
  });

  // One roll (320 ms felt a bit quick).
  static const Duration change = Duration(milliseconds: 500);

  // The leaving text is gone by 70% of a roll and the new text starts at
  // 30%, so they only pass each other briefly, moving apart.
  static const Curve fade = Interval(0.3, 1, curve: Curves.easeOut);

  final TodaySummary summary;
  final VoidCallback onConfirmAll;
  final VoidCallback onCancelAll;
  // Opens the To Prepare sheet. The Orders tab passes its own, so the sheet
  // follows the live summary; without it the sheet shows this summary.
  final VoidCallback? onShowPrepare;
  final bool busy;
  // Off for changes the vendor didn't watch happen (see the Orders tab).
  final bool animate;

  // Today's items to prepare, most first.
  static List<PrepareItem> toPrepare(TodaySummary summary) =>
      summary.toPrepare.where((item) => item.quantity > 0).toList();

  @override
  State<TodaySummaryCard> createState() => _TodaySummaryCardState();
}

// The summary's figures stay short whatever a stall sells ("RM 20699715.00"
// would fill its column and run into To confirm). Money up to RM 99,999.99
// shows in full with commas, then shortened ("RM 123k", "RM 20.7m"); counts
// show in full up to 9,999, then "12.3k".
String summaryMoney(double value) {
  if (value < 100000) {
    final fixed = value.toStringAsFixed(2);
    final dot = fixed.indexOf('.');
    return 'RM ${_withCommas(fixed.substring(0, dot))}${fixed.substring(dot)}';
  }
  return 'RM ${shortNumber(value)}';
}

String summaryCount(int count) =>
    count < 10000 ? _withCommas('$count') : shortNumber(count.toDouble());

String _withCommas(String digits) {
  final out = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return out.toString();
}

// "19k", "12.3k", "123k", "20.7m", "1.2b": one decimal under 100 of a unit,
// none from 100 up, and never a trailing ".0" or "1000k" (that says "1m").
String shortNumber(double value) {
  const units = [(1e9, 'b'), (1e6, 'm'), (1e3, 'k')];
  var index = units.indexWhere((unit) => value >= unit.$1);
  if (index < 0) index = units.length - 1;
  String shown(int at) {
    final scaled = value / units[at].$1;
    final text = scaled >= 100
        ? scaled.toStringAsFixed(0)
        : scaled.toStringAsFixed(1);
    return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
  }

  var text = shown(index);
  if (index > 0 && double.parse(text) >= 1000) {
    index--;
    text = shown(index);
  }
  return '$text${units[index].$2}';
}

// "4 x Nasi Lemak · 3 x Mee Goreng +3 more": as many whole items as fit in
// [maxWidth], then how many more there are (cutting the line short would
// leave "1 x B…", which says nothing). When even the first item is too long,
// its name is shortened instead, so the count of the rest always shows.
String fitPrepareLine(
  List<PrepareItem> items, {
  required double maxWidth,
  required TextStyle? style,
  required TextScaler textScaler,
  required TextDirection textDirection,
}) {
  if (items.isEmpty) return 'Nothing yet';
  double width(String text) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textScaler: textScaler,
      textDirection: textDirection,
      maxLines: 1,
    )..layout();
    final w = painter.width;
    painter.dispose();
    return w;
  }

  String item(PrepareItem item) => '${item.quantity} x ${item.itemName}';
  String line(int shown, String first) {
    final rest = items.length - shown;
    final names = [
      first,
      for (final i in items.skip(1).take(shown - 1)) item(i),
    ];
    return rest == 0 ? names.join(' · ') : '${names.join(' · ')}  +$rest more';
  }

  for (var shown = items.length; shown >= 1; shown--) {
    final text = line(shown, item(items.first));
    if (width(text) <= maxWidth) return text;
  }
  // The first item alone is too long: shorten its name until it fits.
  final first = items.first;
  var name = first.itemName;
  while (name.length > 1) {
    name = name.substring(0, name.length - 1).trimRight();
    final text = line(1, '${first.quantity} x $name…');
    if (width(text) <= maxWidth) return text;
  }
  return line(1, '${first.quantity} x …');
}

class _TodaySummaryCardState extends State<TodaySummaryCard> {
  // Bumped by a change that shouldn't animate: the content is built afresh
  // in its new state. The rolls always keep their normal speed, since an
  // AnimatedSwitcher keeps the speed it had when its last text came in.
  int _fresh = 0;

  static String _says(TodaySummary s) => [
    s.toCollect,
    s.value,
    s.pending,
    for (final item in s.toPrepare)
      '${item.quantity} ${item.itemName} '
          '${[for (final t in item.times) '${t.quantity}@${t.at.millisecondsSinceEpoch}${t.arrival}'].join(',')}',
  ].join('|');

  @override
  void didUpdateWidget(TodaySummaryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.animate && _says(oldWidget.summary) != _says(widget.summary)) {
      _fresh++;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final summary = widget.summary;
    final pending = summary.pending;
    final today = summary.toCollect;
    final items = TodaySummaryCard.toPrepare(summary);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : TodaySummaryCard.change;
    final itemsStyle = theme.textTheme.bodyMedium?.copyWith(
      fontWeight: FontWeight.w700,
      color: items.isEmpty ? AppColors.textMuted : colors.onSurface,
    );

    return Container(
      key: const ValueKey('today-summary'),
      padding: const EdgeInsets.all(AppSpacing.sm + AppSpacing.xs),
      decoration: BoxDecoration(
        color: AppColors.primaryPale,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        key: ValueKey(_fresh),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: _Figure(
                  key: const ValueKey('today-orders'),
                  value: summaryCount(today),
                  label: 'Orders today',
                  duration: duration,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                flex: 4,
                child: _Figure(
                  key: const ValueKey('today-value'),
                  value: summaryMoney(summary.value),
                  label: 'To collect',
                  duration: duration,
                  // Card orders are already paid.
                  info: toCollectInfo,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                flex: 3,
                child: _Figure(
                  key: const ValueKey('today-pending'),
                  value: summaryCount(pending),
                  label: 'To confirm',
                  duration: duration,
                  // Amber while orders wait, like the Pending chip's hue;
                  // green at 0.
                  color: pending > 0 ? AppColors.endingSoon : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Divider(height: 1, color: colors.primary.withValues(alpha: 0.15)),
          const SizedBox(height: AppSpacing.xs),
          // What to prepare, as many whole items as fit, with "To prepare"
          // under it like the figures' labels. Tap for every item.
          InkWell(
            key: const ValueKey('today-to-prepare'),
            borderRadius: BorderRadius.circular(AppRadius.md),
            onTap: items.isEmpty
                ? null
                : widget.onShowPrepare ??
                      () => showToPrepareSheet(
                        context,
                        ValueNotifier(widget.summary),
                      ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        LayoutBuilder(
                          builder: (context, box) => RollingText(
                            fitPrepareLine(
                              items,
                              maxWidth: box.maxWidth,
                              style: itemsStyle,
                              textScaler: MediaQuery.textScalerOf(context),
                              textDirection: Directionality.of(context),
                            ),
                            key: const ValueKey('today-to-prepare-line'),
                            duration: duration,
                            maxLines: 1,
                            style: itemsStyle,
                          ),
                        ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'To prepare',
                            maxLines: 1,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: AppColors.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Always there, greyed out with nothing to show, so the
                  // line never changes.
                  Icon(
                    Icons.chevron_right,
                    size: 20,
                    color: items.isEmpty
                        ? Colors.transparent
                        : AppColors.textMuted,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          // Cancel All and Confirm All, a matched pair on the right like the
          // order cards' buttons. Both are always there, greyed out when
          // there is nothing to do, so the card never changes size.
          SizedBox(
            height: _actionLine,
            child: Align(
              alignment: Alignment.centerRight,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: IntrinsicWidth(
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          key: const ValueKey('cancel-all-today'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: colors.error,
                            side: BorderSide(
                              color: today == 0 || widget.busy
                                  ? colors.onSurface.withValues(alpha: 0.12)
                                  : colors.error.withValues(alpha: 0.6),
                            ),
                            visualDensity: VisualDensity.compact,
                            minimumSize: const Size(0, 36),
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.sm + AppSpacing.xs,
                            ),
                            textStyle: _buttonText(theme),
                          ),
                          onPressed: widget.busy || today == 0
                              ? null
                              : widget.onCancelAll,
                          child: Text(
                            today == 0 ? 'Cancel All' : 'Cancel All ($today)',
                            maxLines: 1,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: FilledButton.tonal(
                          key: const ValueKey('confirm-all-pending'),
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            minimumSize: const Size(0, 36),
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.sm + AppSpacing.xs,
                            ),
                            textStyle: _buttonText(theme),
                          ),
                          onPressed: widget.busy || pending == 0
                              ? null
                              : widget.onConfirmAll,
                          child: widget.busy
                              ? const SizedBox.square(
                                  dimension: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(
                                  pending == 0
                                      ? 'Confirm All'
                                      : 'Confirm All ($pending)',
                                  maxLines: 1,
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static TextStyle? _buttonText(ThemeData theme) =>
      theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700);
}

// The height of the Cancel All and Confirm All line: one small button's tap
// area, the same with or without orders.
const double _actionLine = 40;

// One of the three figures: a big number that rolls when it changes, with a
// small label under it. Both stay on one line, shrinking a little to fit.
// Green, except To confirm's number while orders wait: it turns amber to
// draw attention, with no pill. The label stays grey like the others.
class _Figure extends StatelessWidget {
  const _Figure({
    super.key,
    required this.value,
    required this.label,
    required this.duration,
    this.color,
    this.info,
  });

  final String value;
  final String label;
  final Duration duration;
  final Color? color;
  // Shown when the (i) beside the label is tapped.
  final String? info;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: RollingText(
            value,
            duration: duration,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
              color: color ?? theme.colorScheme.primary,
            ),
          ),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: info == null
              ? Text(
                  label,
                  maxLines: 1,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.textMuted,
                  ),
                )
              : Tooltip(
                  key: const ValueKey('to-collect-info'),
                  message: info,
                  triggerMode: TooltipTriggerMode.tap,
                  showDuration: const Duration(seconds: 4),
                  // A small bubble by the (i), not a strip across the screen.
                  constraints: const BoxConstraints(
                    maxWidth: toCollectInfoWidth,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xs + 2,
                  ),
                  textAlign: TextAlign.center,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(width: 2),
                      const Icon(
                        Icons.info_outline,
                        size: 13,
                        color: AppColors.textMuted,
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

// The (i) beside "To collect".
const String toCollectInfo =
    "Card payments are already paid, so they aren't included.";

// The bubble's widest, so the sentence wraps onto a few short lines.
const double toCollectInfoWidth = 200;

// Everything to prepare today, item by item, in the summary's order. It
// follows [summary] while open, so a new or cancelled order shows at once,
// its quantity rolling like the card's numbers. It opens above the nav bar,
// like every sheet opened from a tab.
Future<void> showToPrepareSheet(
  BuildContext context,
  ValueListenable<TodaySummary?> summary,
) => showModalBottomSheet<void>(
  context: context,
  useRootNavigator: true,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (context) => ValueListenableBuilder<TodaySummary?>(
    valueListenable: summary,
    builder: (context, value, _) => _ToPrepareList(
      items: value == null ? const [] : TodaySummaryCard.toPrepare(value),
    ),
  ),
);

// When the list changes, the sheet's height glides to the new size, a
// quantity that changes rolls in place and a line of times that changes fades
// across. Rows keep their place: a new item fades and opens in where it
// belongs, an item no longer wanted fades and closes up, and the list keeps
// its scroll position.
class _ToPrepareList extends StatelessWidget {
  const _ToPrepareList({required this.items});

  final List<PrepareItem> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : TodaySummaryCard.change;
    return SafeArea(
      child: RepaintBoundary(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.7,
          ),
          child: ListView(
            key: const ValueKey('to-prepare-sheet'),
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              0,
              AppSpacing.md,
              AppSpacing.md,
            ),
            children: [
              Text(
                'To Prepare Today',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              GlideSize(
                duration: duration,
                curve: Curves.easeInOutCubic,
                alignment: Alignment.topLeft,
                child: AnimatedSwitcher(
                  duration: duration,
                  child: items.isEmpty
                      ? Text(
                          'Nothing to prepare yet.',
                          key: const ValueKey('to-prepare-empty'),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: AppColors.textMuted,
                          ),
                        )
                      : const SizedBox(
                          key: ValueKey('to-prepare-rows'),
                          width: double.infinity,
                        ),
                ),
              ),
              _PrepareRows(items: items, duration: duration),
            ],
          ),
        ),
      ),
    );
  }
}

// The rows of [items], each kept by its item name, so an update changes rows
// in place. A row whose item is gone stays where it was while it fades and
// closes up.
class _PrepareRows extends StatefulWidget {
  const _PrepareRows({required this.items, required this.duration});

  final List<PrepareItem> items;
  final Duration duration;

  @override
  State<_PrepareRows> createState() => _PrepareRowsState();
}

class _PrepareRowsState extends State<_PrepareRows> {
  // Each row's item, and whether it is leaving.
  late List<(PrepareItem, bool)> _rows = [
    for (final item in widget.items) (item, false),
  ];
  // Items that arrive in this update, which open in rather than just show.
  Set<String> _arriving = {};

  @override
  void didUpdateWidget(_PrepareRows old) {
    super.didUpdateWidget(old);
    final names = {for (final item in widget.items) item.itemName};
    final before = {for (final (item, _) in _rows) item.itemName};
    final rows = [for (final item in widget.items) (item, false)];
    if (widget.duration > Duration.zero) {
      // A leaving row goes back after the row it followed, or first.
      for (final (index, (item, _)) in _rows.indexed) {
        if (names.contains(item.itemName)) continue;
        var at = 0;
        for (var i = index - 1; i >= 0; i--) {
          final previous = _rows[i].$1.itemName;
          final found = rows.indexWhere((row) => row.$1.itemName == previous);
          if (found >= 0) {
            at = found + 1;
            break;
          }
        }
        rows.insert(at, (item, true));
      }
    }
    _arriving = {
      for (final item in widget.items)
        if (!before.contains(item.itemName)) item.itemName,
    };
    _rows = rows;
  }

  void _gone(String name) {
    if (!mounted) return;
    setState(
      () => _rows.removeWhere((row) => row.$2 && row.$1.itemName == name),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (item, leaving) in _rows)
        PresenceTransition(
          key: ValueKey('to-prepare-${item.itemName}'),
          visible: !leaving,
          enter: _arriving.contains(item.itemName),
          duration: widget.duration,
          onGone: () => _gone(item.itemName),
          child: _PrepareRow(item: item, duration: widget.duration),
        ),
    ],
  );
}

// Shows [child], opening and fading it in when it [enter]s. Once [visible]
// turns false it closes up and fades out, then calls [onGone].
class PresenceTransition extends StatefulWidget {
  const PresenceTransition({
    super.key,
    required this.visible,
    required this.enter,
    required this.duration,
    required this.onGone,
    required this.child,
  });

  final bool visible;
  final bool enter;
  final Duration duration;
  final VoidCallback onGone;
  final Widget child;

  @override
  State<PresenceTransition> createState() => _PresenceTransitionState();
}

class _PresenceTransitionState extends State<PresenceTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: !widget.visible || (widget.enter && widget.duration > Duration.zero)
        ? 0
        : 1,
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeInOutCubic,
  );
  // Shows early while it opens and goes early while it closes, so the room
  // it takes is never seen empty for long.
  late final Animation<double> _opacity = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0, 0.6, curve: Curves.easeOut),
    reverseCurve: const Interval(0.4, 1, curve: Curves.easeIn),
  );

  @override
  void initState() {
    super.initState();
    if (widget.visible && _controller.value < 1) _controller.forward();
  }

  @override
  void didUpdateWidget(PresenceTransition old) {
    super.didUpdateWidget(old);
    _controller.duration = widget.duration;
    if (old.visible && !widget.visible) {
      _controller.reverse().whenComplete(() {
        if (mounted && !widget.visible) widget.onGone();
      });
    } else if (!old.visible && widget.visible) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizeTransition(
    sizeFactor: _curve,
    alignment: Alignment.topLeft,
    child: FadeTransition(opacity: _opacity, child: widget.child),
  );
}

class _PrepareRow extends StatelessWidget {
  const _PrepareRow({required this.item, required this.duration});

  final PrepareItem item;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final times = [
      for (final t in item.times)
        '${t.quantity}@${t.at.millisecondsSinceEpoch}${t.arrival}',
    ].join(',');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48),
            child: RollingText(
              '${item.quantity} x',
              duration: duration,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.itemName, style: theme.textTheme.bodyMedium),
                // When it's wanted, always under the name, so every item
                // reads the same way. A change fades across while the row's
                // height glides.
                GlideSize(
                  duration: duration,
                  curve: Curves.easeInOutCubic,
                  alignment: Alignment.topLeft,
                  child: AnimatedSwitcher(
                    duration: duration,
                    switchInCurve: TodaySummaryCard.fade,
                    switchOutCurve: const Interval(
                      0.3,
                      1,
                      curve: Curves.easeIn,
                    ),
                    layoutBuilder: (current, previous) => Stack(
                      alignment: Alignment.topLeft,
                      children: [...previous, ?current],
                    ),
                    child: item.times.isEmpty
                        ? const SizedBox(
                            key: ValueKey('no-times'),
                            width: double.infinity,
                          )
                        : Padding(
                            key: ValueKey('times:$times'),
                            padding: const EdgeInsets.only(top: 2),
                            child: _WantedTimes(
                              key: ValueKey(
                                'to-prepare-times-${item.itemName}',
                              ),
                              times: item.times,
                              single: item.times.length == 1,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// When an item's portions are wanted, under its name. One
// time reads "from 12:30 PM" (pickup opens; nobody gave a time) or "at 🚶
// 1:30 PM" (a customer's arrival time). Several read "1 from 12:00 PM · 1
// at 🚶 1:30 PM", soonest first.
class _WantedTimes extends StatelessWidget {
  const _WantedTimes({super.key, required this.times, this.single = false});

  final List<PrepareTime> times;
  final bool single;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(
      color: AppColors.textMuted,
    );
    final localizations = MaterialLocalizations.of(context);
    String clock(DateTime at) =>
        localizations.formatTimeOfDay(TimeOfDay.fromDateTime(at));
    InlineSpan walking() => WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: Padding(
        padding: const EdgeInsets.only(right: 2),
        child: Icon(
          Icons.directions_walk,
          size: 14,
          color: theme.colorScheme.primary,
          semanticLabel: 'arriving',
        ),
      ),
    );
    final spans = <InlineSpan>[];
    for (final (index, time) in times.indexed) {
      if (index > 0) spans.add(const TextSpan(text: ' · '));
      final count = single ? '' : '${time.quantity} ';
      if (time.arrival) {
        spans
          ..add(TextSpan(text: '${count}at '))
          ..add(walking())
          ..add(TextSpan(text: clock(time.at)));
      } else {
        spans.add(TextSpan(text: '${count}from ${clock(time.at)}'));
      }
    }
    return Text.rich(TextSpan(style: style, children: spans));
  }
}

// AnimatedSize, except that a zero duration (the phone's "remove animations"
// setting, or a change the vendor didn't watch) changes size at once. A
// zero-length AnimatedSize finishes in the middle of layout, which Flutter
// rejects with a "mutated in its own performLayout" error.
class GlideSize extends StatefulWidget {
  const GlideSize({
    super.key,
    required this.duration,
    required this.child,
    this.curve = Curves.easeInOutCubic,
    this.alignment = Alignment.center,
  });

  final Duration duration;
  final Curve curve;
  final AlignmentGeometry alignment;
  final Widget child;

  @override
  State<GlideSize> createState() => _GlideSizeState();
}

class _GlideSizeState extends State<GlideSize> {
  // Keeps the child's state (an AnimatedSwitcher's old content, say) when
  // the size animation is switched on or off.
  final GlobalKey _child = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final child = KeyedSubtree(key: _child, child: widget.child);
    return widget.duration == Duration.zero
        ? child
        : AnimatedSize(
            duration: widget.duration,
            curve: widget.curve,
            alignment: widget.alignment,
            child: child,
          );
  }
}

// A line of text that rolls when it changes: the old text slides up and
// fades, the new text slides in from below, clipped to the line.
class RollingText extends StatelessWidget {
  const RollingText(
    this.text, {
    super.key,
    required this.duration,
    this.style,
    this.maxLines,
  });

  final String text;
  final Duration duration;
  final TextStyle? style;
  final int? maxLines;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: AnimatedSwitcher(
      duration: duration,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.centerLeft,
        children: [...previous, ?current],
      ),
      transitionBuilder: (child, animation) {
        // The new text comes up from below; the old one (playing this in
        // reverse) leaves upwards.
        final incoming = child.key == ValueKey(text);
        final offset = Tween<Offset>(
          begin: Offset(0, incoming ? 0.8 : -0.8),
          end: Offset.zero,
        ).animate(animation);
        return FadeTransition(
          opacity: CurvedAnimation(
            parent: animation,
            curve: TodaySummaryCard.fade,
          ),
          child: SlideTransition(position: offset, child: child),
        );
      },
      child: Text(
        text,
        key: ValueKey(text),
        style: style,
        maxLines: maxLines,
        overflow: maxLines == null ? null : TextOverflow.ellipsis,
        softWrap: maxLines == null,
      ),
    ),
  );
}
