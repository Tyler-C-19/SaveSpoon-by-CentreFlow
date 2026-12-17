import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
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
      color: AppColors.textMuted,
    );

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          0,
          AppSpacing.md,
          AppSpacing.md,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    'When Will You Arrive?',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('arrival-close'),
                  tooltip: 'Close',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            Text(
              'Optional. The vendor sees this time, and you can still come '
              'any time during pickup.',
              style: muted,
            ),
            const SizedBox(height: AppSpacing.xs),
            if (left <= 0)
              // The last change gets a clear warning, not a muted note.
              Container(
                key: const ValueKey('arrival-last-change'),
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: AppColors.warningPale,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      size: 18,
                      color: AppColors.onWarning,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        'This is your last change. If you arrive later than '
                        'this, your food may not be fresh.',
                        key: const ValueKey('arrival-saves-left'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.onWarning,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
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
            // One wheel of 15-minute times inside the pickup window.
            SizedBox(
              key: const ValueKey('arrival-wheel'),
              height: _wheelItem * 4,
              child: ListWheelScrollView.useDelegate(
                controller: _wheel,
                itemExtent: _wheelItem,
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
            const SizedBox(height: AppSpacing.md),
            FilledButton(
              key: const ValueKey('arrival-save'),
              onPressed: changed
                  ? () => Navigator.pop(context, ArrivalChoice(chosen))
                  : null,
              child: const Text('Save Arrival Time'),
            ),
            if (current != null) ...[
              const SizedBox(height: AppSpacing.sm),
              TextButton(
                key: const ValueKey('arrival-clear'),
                onPressed: () =>
                    Navigator.pop(context, const ArrivalChoice(null)),
                child: const Text('Clear Arrival Time'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
