import '../../seller_profile/domain/geo_point.dart';
import 'listing.dart';
import 'search_filters.dart';

// Searching at least this many words reads them as a sentence.
const int sentenceWords = 3;

// The longest keyword the search takes.
const int keywordMaxLength = 50;

bool isSentence(String text) =>
    text.trim().split(RegExp(r'\s+')).length >= sentenceWords;

String shortenedKeyword(String text) => text.length <= keywordMaxLength
    ? text
    : text.substring(0, keywordMaxLength).trimRight();

// A campus place a sentence asked to be near.
class SearchPlace {
  const SearchPlace({required this.name, required this.point, this.within});

  factory SearchPlace.fromJson(Map<String, dynamic> json) => SearchPlace(
    name: json['name'] as String,
    within: (json['within'] as num?)?.toInt(),
    point: GeoPoint(
      (json['lat'] as num).toDouble(),
      (json['lng'] as num).toDouble(),
    ),
  );

  final String name;
  final GeoPoint point;
  // Metres from the place; farther food is left out.
  final int? within;
}

// What a search sentence was understood to ask for.
class SearchUnderstanding {
  const SearchUnderstanding({
    required this.byAi,
    required this.keyword,
    required this.filters,
    this.place,
    this.nearMe = false,
    this.needsLocation = false,
    this.cantFilter = const [],
  });

  factory SearchUnderstanding.fromJson(Map<String, dynamic> json) {
    final filters = json['filters'] as Map<String, dynamic>? ?? const {};
    final place = json['place'];
    return SearchUnderstanding(
      byAi: json['source'] == 'ai',
      keyword: json['keyword'] as String? ?? '',
      filters: SearchFilters.fromQuery({
        for (final MapEntry(:key, :value) in filters.entries)
          if (value is String) key: value,
      }),
      place: place is Map<String, dynamic> ? SearchPlace.fromJson(place) : null,
      nearMe: json['nearMe'] == true,
      needsLocation: json['needsLocation'] == true,
      cantFilter: [
        for (final item in json['cantFilter'] as List? ?? const [])
          if (item is String) item,
      ],
    );
  }

  final bool byAi;
  final String keyword;
  final SearchFilters filters;
  final SearchPlace? place;
  final bool nearMe;
  final bool needsLocation;
  final List<String> cantFilter;

  // Whether the sentence gave anything beyond its words to search for.
  bool get readSomething =>
      filters.hasFilters ||
      filters.sort != null ||
      place != null ||
      nearMe ||
      needsLocation ||
      cantFilter.isNotEmpty;

  // Shown on the Nearest chip while the sentence's place or "near me" is used.
  String? get nearLabel => place != null
      ? 'Near ${place!.name}'
      : nearMe
      ? 'Near Me'
      : null;

  SearchUnderstanding withoutKeyword() => _copy(keyword: '');

  SearchUnderstanding withoutPlace() => _copy(clearPlace: true);

  SearchUnderstanding _copy({String? keyword, bool clearPlace = false}) =>
      SearchUnderstanding(
        byAi: byAi,
        keyword: keyword ?? this.keyword,
        filters: filters,
        place: clearPlace ? null : place,
        nearMe: !clearPlace && nearMe,
        needsLocation: needsLocation,
        cantFilter: cantFilter,
      );
}

// What was last searched on the map, for Search to pick up on return.
class MapSearch {
  const MapSearch({
    required this.text,
    required this.filters,
    this.understanding,
  });

  final String text;
  final SearchFilters filters;
  final SearchUnderstanding? understanding;
}

// A stall in the Stalls row: its name matches the search.
class NamedStall {
  const NamedStall({
    required this.stallName,
    required this.verified,
    required this.itemsOnSale,
    required this.listing,
    this.photoUrl,
  });

  factory NamedStall.fromJson(Map<String, dynamic> json) => NamedStall(
    stallName: json['stallName'] as String? ?? '',
    verified: json['verified'] == true,
    itemsOnSale: (json['itemsOnSale'] as num?)?.toInt() ?? 0,
    photoUrl: json['photoUrl'] as String?,
    listing: Listing.fromJson(json['listing'] as Map<String, dynamic>),
  );

  final String stallName;
  final bool verified;
  final int itemsOnSale;
  final String? photoUrl;
  // One of the stall's items on sale, used to open its stall page.
  final Listing listing;
}
