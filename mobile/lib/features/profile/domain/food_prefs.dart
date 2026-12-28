import 'package:flutter/foundation.dart';

import '../../listings/domain/listing.dart';

// What a customer wants food picked by: halal only, and allergens to avoid.
@immutable
class FoodPrefs {
  const FoodPrefs({this.halalOnly = false, this.avoid = const []});

  factory FoodPrefs.fromJson(Object? json) {
    if (json is! Map) return none;
    final avoid = json['avoid'];
    return FoodPrefs(
      halalOnly: json['halalOnly'] == true,
      avoid: avoid is List ? inListOrder(avoid.whereType<String>()) : const [],
    );
  }

  static const FoodPrefs none = FoodPrefs();

  final bool halalOnly;

  // In the same order as ListingOptions.allergens.
  final List<String> avoid;

  bool get isEmpty => !halalOnly && avoid.isEmpty;

  String get avoidLabel =>
      avoid.isEmpty ? 'None' : avoid.map(allergenLabel).join(', ');

  static List<String> inListOrder(Iterable<String> values) {
    final chosen = values.toSet();
    return [
      for (final allergen in ListingOptions.allergens)
        if (chosen.contains(allergen)) allergen,
    ];
  }

  Map<String, Object> toJson() => {'halalOnly': halalOnly, 'avoid': avoid};

  @override
  bool operator ==(Object other) =>
      other is FoodPrefs &&
      other.halalOnly == halalOnly &&
      listEquals(other.avoid, avoid);

  @override
  int get hashCode => Object.hash(halalOnly, Object.hashAll(avoid));
}
