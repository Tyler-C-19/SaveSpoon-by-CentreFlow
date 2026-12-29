// The weekdays a listing goes back on sale by itself, Monday 1 to Sunday 7,
// with the stock for each new round. Keep in sync with backend listingValidators.js.
class ListingRepeat {
  const ListingRepeat({required this.days, required this.quantity});

  static const List<int> everyDay = [1, 2, 3, 4, 5, 6, 7];
  static const List<String> dayNames = [
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  static ListingRepeat? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final days = [
      for (final day in json['days'] as List? ?? const []) day as int,
    ];
    final quantity = json['quantity'] as int?;
    if (days.isEmpty || quantity == null) return null;
    return ListingRepeat(days: days, quantity: quantity);
  }

  final List<int> days;
  final int quantity;

  Map<String, dynamic> toJson() => {
    'days': [...days]..sort(),
    'quantity': quantity,
  };

  static String dayName(int day) => dayNames[day - 1];

  String get daysLabel {
    final sorted = [...days]..sort();
    if (sorted.length == 7) return 'Every day';
    if (sorted.join() == '12345') return 'Weekdays';
    if (sorted.join() == '67') return 'Weekends';
    return sorted.map(dayName).join(', ');
  }

  String get label => '$daysLabel · $quantity each';

  bool sameAs(ListingRepeat? other) =>
      other != null &&
      quantity == other.quantity &&
      ([...days]..sort()).join() == ([...other.days]..sort()).join();
}
