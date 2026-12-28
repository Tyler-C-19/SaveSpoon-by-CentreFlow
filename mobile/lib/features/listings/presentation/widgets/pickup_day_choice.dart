import 'package:flutter/material.dart';

import '../../domain/pickup_times.dart';

class PickupDayChoice extends StatelessWidget {
  const PickupDayChoice({
    super.key,
    required this.day,
    required this.onChanged,
  });

  final PickupDay day;
  // Null while the pickup time is locked.
  final ValueChanged<PickupDay>? onChanged;

  @override
  Widget build(BuildContext context) => SegmentedButton<PickupDay>(
    key: const ValueKey('pickup-day'),
    segments: const [
      ButtonSegment(value: PickupDay.today, label: Text('Today')),
      ButtonSegment(value: PickupDay.tomorrow, label: Text('Tomorrow')),
    ],
    selected: {day},
    showSelectedIcon: false,
    onSelectionChanged: onChanged == null
        ? null
        : (values) => onChanged!(values.first),
  );
}
