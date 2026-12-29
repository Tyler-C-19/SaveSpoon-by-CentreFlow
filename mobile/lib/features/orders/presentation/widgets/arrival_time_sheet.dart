import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/info_box.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../../core/widgets/sheet_heading.dart';
import '../../domain/order.dart';

const Duration arrivalStep = Duration(minutes: 15);
const int _maxSlots = 48;

class ArrivalChoice {
  const ArrivalChoice(this.time);

  // Null clears the arrival time.
  final DateTime? time;
}

String arrivalTimeLabel(BuildContext context, DateTime time) =>
    MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(time));

// Times the customer can choose: every 15 minutes from pickup opening (or
// now, if pickup is already running) up to pickup end, which is always
// offered.
List<DateTime> arrivalSlots(DateTime start, DateTime end, DateTime now) {
  var first = start;
  if (now.isAfter(start)) {
    final step = arrivalStep.inMicroseconds;
    final since = now.difference(start).inMicroseconds;
    first = start.add(Duration(microseconds: (since / step).ceil() * step));
  }
  final slots = <DateTime>[];
  for (
    var time = first;
    !time.isAfter(end) && slots.length < _maxSlots;
    time = time.add(arrivalStep)
  ) {
    slots.add(time);
  }
  if (slots.isEmpty || slots.last != end) {
    if (slots.length == _maxSlots) slots.removeLast();
    if (end.isAfter(now)) slots.add(end);
  }
  return slots;
}

// Returns the chosen time, an ArrivalChoice with no time to clear it, or
// null when nothing changes.
Future<ArrivalChoice?> showArrivalTimeSheet(
  BuildContext context,
  Order order,
) => showModalBottomSheet<ArrivalChoice>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => _ArrivalSheet(order: order),
);

class _ArrivalSheet extends StatefulWidget {
  const _ArrivalSheet({required this.order});

  final Order order;

  @override
  State<_ArrivalSheet> createState() => _ArrivalSheetState();
}

class _ArrivalSheetState extends State<_ArrivalSheet> {
  static const double _wheelItem = 40;

  late final List<DateTime> _slots = _withCurrent(
    arrivalSlots(
      widget.order.pickupStart,
      widget.order.pickupEnd,
      DateTime.now(),
    ),
  );
  late int _index = _startIndex();
  late final FixedExtentScrollController _wheel = FixedExtentScrollController(
    initialItem: _index,
  );

  // A saved time off the 15-minute steps (set elsewhere) is added in its
  // place, so the wheel can open on it.
  List<DateTime> _withCurrent(List<DateTime> slots) {
    final current = widget.order.arriveAround;
    if (current == null || _indexOf(slots, current) >= 0) return slots;
    if (current.isBefore(widget.order.pickupStart) ||
        current.isAfter(widget.order.pickupEnd)) {
      return slots;
    }
    return [...slots, current]..sort();
  }

  static int _indexOf(List<DateTime> slots, DateTime time) =>
      slots.indexWhere((slot) => slot.isAtSameMomentAs(time));

  // Opens on the saved time, or the first time still to come.
  int _startIndex() {
    final current = widget.order.arriveAround;
    final at = current == null ? -1 : _indexOf(_slots, current);
    return at < 0 ? 0 : at;
  }

  @override
  void dispose() {
    _wheel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final order = widget.order;
    final current = order.arriveAround;
    final chosen = _slots.isEmpty ? null : _slots[_index];
    final left = order.arrivalSavesLeft - 1;
    // The same time again is not a change, and would use up a save.
    final same =
        chosen != null && current != null && chosen.isAtSameMomentAs(current);
    final changed = chosen != null && !same;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    final wheelItem = _wheelItem * LargeText.iconScale(context);
    final large = LargeText.isLarge(context);

    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetHeading(
            'When Will You Arrive?',
            key: const ValueKey('arrival-heading'),
          ),
          Flexible(
            child: ScrollEdgeFade(
              maskKey: const ValueKey('arrival-sheet-fade'),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  0,
                  AppSpacing.lg,
                  AppSpacing.sm,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // At large text the wheel comes first, so it is in view
                    // without scrolling; the notes follow it.
                    if (!large) ...[
                      Text(
                        'Optional. The stall sees this time, and you can still come '
                        'any time during pickup.',
                        style: muted,
                      ),
                      SizedBox(
                        height: left <= 0
                            ? AppSpacing.sm + AppSpacing.xs
                            : AppSpacing.xs,
                      ),
                      if (left <= 0)
                        // The last change gets a clear warning, not a muted note.
                        InfoBox(
                          key: const ValueKey('arrival-last-change'),
                          tone: InfoTone.warning,
                          icon: Icons.warning_amber_rounded,
                          child: Text(
                            'This is your last change. If you arrive later than '
                            'this, your food may not be fresh.',
                            key: const ValueKey('arrival-saves-left'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: AppColors.onWarning,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        )
                      else
                        Text(
                          left == 1
                              ? 'After this you can change it 1 more time.'
                              : 'After this you can change it $left more times.',
                          key: const ValueKey('arrival-saves-left'),
                          style: muted,
                        ),
                      const SizedBox(height: AppSpacing.sm),
                    ],
                    // One wheel of 15-minute times inside the pickup window.
                    SizedBox(
                      key: const ValueKey('arrival-wheel'),
                      height: wheelItem * (large ? 3 : 4),
                      // The wheel's own scrolling never moves the sheet's fade.
                      child: NotificationListener<ScrollNotification>(
                        onNotification: (_) => true,
                        child: NotificationListener<ScrollMetricsNotification>(
                          onNotification: (_) => true,
                          child: ListWheelScrollView.useDelegate(
                            controller: _wheel,
                            itemExtent: wheelItem,
                            diameterRatio: 1.6,
                            perspective: 0.004,
                            physics: const FixedExtentScrollPhysics(),
                            onSelectedItemChanged: (index) =>
                                setState(() => _index = index),
                            overAndUnderCenterOpacity: 0.45,
                            childDelegate: ListWheelChildBuilderDelegate(
                              childCount: _slots.length,
                              builder: (context, index) => Center(
                                child: Text(
                                  arrivalTimeLabel(context, _slots[index]),
                                  key: ValueKey(
                                    'arrival-slot-${_slots[index].toIso8601String()}',
                                  ),
                                  style: index == _index
                                      ? theme.textTheme.titleLarge?.copyWith(
                                          fontWeight: FontWeight.w700,
                                          color: theme.colorScheme.primary,
                                        )
                                      : theme.textTheme.titleMedium,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (same)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.xs),
                        child: Text(
                          'Pick a different time',
                          key: const ValueKey('arrival-same-time'),
                          textAlign: TextAlign.center,
                          style: muted,
                        ),
                      ),
                    if (large) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'Optional. The stall sees this time, and you can still come '
                        'any time during pickup.',
                        style: muted,
                      ),
                      SizedBox(
                        height: left <= 0
                            ? AppSpacing.sm + AppSpacing.xs
                            : AppSpacing.xs,
                      ),
                      if (left <= 0)
                        // The last change gets a clear warning, not a muted note.
                        InfoBox(
                          key: const ValueKey('arrival-last-change'),
                          tone: InfoTone.warning,
                          icon: Icons.warning_amber_rounded,
                          child: Text(
                            'This is your last change. If you arrive later than '
                            'this, your food may not be fresh.',
                            key: const ValueKey('arrival-saves-left'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: AppColors.onWarning,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        )
                      else
                        Text(
                          left == 1
                              ? 'After this you can change it 1 more time.'
                              : 'After this you can change it $left more times.',
                          key: const ValueKey('arrival-saves-left'),
                          style: muted,
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          // The buttons stay in view under the words as they scroll.
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              AppSpacing.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton(
                  key: const ValueKey('arrival-save'),
                  onPressed: changed
                      ? () => Navigator.pop(context, ArrivalChoice(chosen))
                      : null,
                  child: const Text(
                    'Save Arrival Time',
                    textAlign: TextAlign.center,
                  ),
                ),
                if (current != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  TextButton(
                    key: const ValueKey('arrival-clear'),
                    onPressed: () =>
                        Navigator.pop(context, const ArrivalChoice(null)),
                    child: const Text(
                      'Clear Arrival Time',
                      textAlign: TextAlign.center,
                    ),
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
