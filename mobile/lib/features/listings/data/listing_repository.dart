import '../../../core/network/api_client.dart';
import '../../profile/domain/photo_crop.dart';
import '../../seller_profile/domain/vendor_info.dart';
import '../domain/listing.dart';
import '../domain/listing_repeat.dart';
import '../domain/search_filters.dart';
import '../domain/smart_search.dart';
import '../../map/domain/map_stall.dart';
import '../../seller_profile/domain/geo_point.dart';
import '../../seller_profile/domain/stall_details.dart';
import '../../sales/domain/sales_summary.dart';

class AllergenSuggestion {
  const AllergenSuggestion({
    required this.allergens,
    required this.otherAllergens,
  });

  final List<String> allergens;
  final List<String> otherAllergens;
}

class ListingPage {
  const ListingPage({required this.listings, required this.hasMore});

  final List<Listing> listings;
  final bool hasMore;
}

class SearchResults {
  const SearchResults({
    required this.listings,
    required this.hasMore,
    this.otherStalls = const [],
    this.stalls = const [],
  });

  final List<Listing> listings;
  final bool hasMore;
  final List<Listing> otherStalls;
  final List<NamedStall> stalls;
}

class SmartSearchResults {
  const SmartSearchResults({
    required this.understanding,
    required this.results,
  });

  final SearchUnderstanding understanding;
  final SearchResults results;
}

// Home's picked food: For You, and Others Saved These Today.
class Recommendations {
  const Recommendations({
    this.forYou = const [],
    this.savedMostToday = const [],
  });

  factory Recommendations.fromJson(dynamic data) => Recommendations(
    forYou: _listingsIn(data['forYou']),
    savedMostToday: _listingsIn(data['savedMostToday']),
  );

  static List<Listing> _listingsIn(dynamic items) => [
    for (final item in items as List? ?? const [])
      Listing.fromJson(item as Map<String, dynamic>),
  ];

  static const Recommendations none = Recommendations();

  final List<Listing> forYou;
  final List<Listing> savedMostToday;
}

// A vendor's own listing plus the items sold in its earlier rounds.
class OwnListing {
  const OwnListing({
    required this.listing,
    required this.pastSold,
    this.activeOrderCount = 0,
    this.unpaidOrderCount = 0,
  });

  final Listing listing;
  final int pastSold;
  final int activeOrderCount;
  // Active orders a customer is still paying for, not on the Orders page yet.
  final int unpaidOrderCount;

  int get totalSold => pastSold + listing.soldCount;
}

class StockChangedException implements Exception {
  const StockChangedException(this.message, this.current);

  static const String code = 'STOCK_CHANGED';

  final String message;
  final Listing current;
}

class ListingRepository {
  ListingRepository(this.api);

  final ApiClient api;

  List<Listing> _parseListings(dynamic data) => [
    for (final item in data['listings'] as List? ?? const [])
      Listing.fromJson(item as Map<String, dynamic>),
  ];

  Future<ListingPage> fetchAvailable({int page = 1}) async {
    final data = await api.get('/api/listings?page=$page');
    return ListingPage(
      listings: _parseListings(data),
      hasMore: data['hasMore'] as bool? ?? false,
    );
  }

  Future<List<Listing>> fetchRunningOut() async =>
      _parseListings(await api.get('/api/listings/running-out'));

  // [near] makes distance count when the phone's location is known.
  Future<Recommendations> fetchRecommendations({GeoPoint? near}) async {
    final params = Uri(queryParameters: _nearQuery(near)).query;
    final data = await api.get(
      '/api/listings/recommendations${params.isEmpty ? '' : '?$params'}',
    );
    return Recommendations.fromJson(data);
  }

  Future<ListingPage> fetchFavourites() async {
    final data = await api.get('/api/listings/favourites');
    return ListingPage(
      listings: _parseListings(data),
      hasMore: data['hasMore'] as bool? ?? false,
    );
  }

  // The keyword can be left empty once a filter or sort is chosen.
  // [near] is only sent for the Nearest sort.
  Future<SearchResults> search(
    String query, {
    int page = 1,
    SearchFilters filters = SearchFilters.none,
    GeoPoint? near,
    int? within,
  }) async {
    final keyword = query.trim();
    final params = Uri(
      queryParameters: {
        if (keyword.isNotEmpty) 'q': keyword,
        ...filters.forKeyword(hasKeyword: keyword.isNotEmpty).toQuery(),
        ..._nearQuery(near),
        if (near != null && within != null) 'within': '$within',
        'page': '$page',
      },
    ).query;
    return _parseResults(await api.get('/api/listings/search?$params'));
  }

  SearchResults _parseResults(dynamic data) => SearchResults(
    listings: _parseListings(data),
    hasMore: data['hasMore'] as bool? ?? false,
    otherStalls: _parseListings({'listings': data['otherStalls']}),
    stalls: [
      for (final item in data['stalls'] as List? ?? const [])
        NamedStall.fromJson(item as Map<String, dynamic>),
    ],
  );

  // A sentence read into filters by the server, without running the search.
  Future<SearchUnderstanding> understandSearch(
    String text, {
    GeoPoint? here,
  }) async {
    final params = Uri(
      queryParameters: {'q': text.trim(), ..._nearQuery(here), 'results': '0'},
    ).query;
    final data = await api.get('/api/listings/smart-search?$params');
    return SearchUnderstanding.fromJson(
      data['understood'] as Map<String, dynamic>,
    );
  }

  // A sentence read into filters by the server, with the first page of what
  // they find. [here] is only used for "near me".
  Future<SmartSearchResults> smartSearch(String text, {GeoPoint? here}) async {
    final params = Uri(queryParameters: {'q': text.trim(), ..._nearQuery(here)})
        .query;
    final data = await api.get('/api/listings/smart-search?$params');
    return SmartSearchResults(
      understanding: SearchUnderstanding.fromJson(
        data['understood'] as Map<String, dynamic>,
      ),
      results: _parseResults(data),
    );
  }

  // Rounded to about 110 m before it leaves the phone.
  Map<String, String> _nearQuery(GeoPoint? near) => near == null
      ? const {}
      : {
          'lat': near.lat.toStringAsFixed(3),
          'lng': near.lng.toStringAsFixed(3),
        };

  // Stalls with food on sale now, filtered like Search when [filters] or
  // [query] are given.
  Future<List<MapStall>> fetchMap({
    String query = '',
    SearchFilters filters = SearchFilters.none,
    GeoPoint? near,
    int? within,
  }) {
    final params = _mapParams(query, filters, near, within);
    final ahead = _mapAhead;
    _mapAhead = null;
    if (ahead != null &&
        ahead.params == params &&
        DateTime.now().difference(ahead.at) < mapAheadFor) {
      return ahead.stalls;
    }
    return _getMap(params);
  }

  // How long stalls loaded ahead stay good for the map.
  static const Duration mapAheadFor = Duration(minutes: 1);

  ({String params, DateTime at, Future<List<MapStall>> stalls})? _mapAhead;

  // Starts loading the map's stalls for a search, so the map opens with them.
  void preloadMap({
    String query = '',
    SearchFilters filters = SearchFilters.none,
    GeoPoint? near,
    int? within,
  }) {
    final params = _mapParams(query, filters, near, within);
    if (_mapAhead?.params == params) return;
    _mapAhead = (
      params: params,
      at: DateTime.now(),
      stalls: _getMap(params)..ignore(),
    );
  }

  String _mapParams(
    String query,
    SearchFilters filters,
    GeoPoint? near,
    int? within,
  ) {
    final keyword = query.trim();
    return Uri(
      queryParameters: {
        if (keyword.isNotEmpty) 'q': keyword,
        ...filters.copyWith(sort: null).toQuery(),
        if (near != null && within != null) ...{
          ..._nearQuery(near),
          'within': '$within',
        },
      },
    ).query;
  }

  Future<List<MapStall>> _getMap(String params) async {
    final data = await api.get(
      params.isEmpty ? '/api/listings/map' : '/api/listings/map?$params',
    );
    return [
      for (final item in data['stalls'] as List? ?? const [])
        ?MapStall.fromJson(item as Map<String, dynamic>),
    ];
  }

  Future<Listing> fetchDetails(String id) async {
    final data = await api.get('/api/listings/$id');
    return Listing.fromJson(data['listing'] as Map<String, dynamic>);
  }

  // Vendor info is kept briefly so the pane can open already filled.
  static const Duration vendorInfoFresh = Duration(seconds: 30);
  final Map<String, (DateTime, VendorInfo)> _vendorInfo = {};
  final Map<String, Future<VendorInfo>> _vendorInfoLoading = {};

  // [all] includes the listing itself in the stall's items (from the map).
  String _vendorInfoKey(String listingId, bool all) =>
      all ? '$listingId?all' : listingId;

  VendorInfo? cachedVendorInfo(String listingId, {bool all = false}) =>
      _vendorInfo[_vendorInfoKey(listingId, all)]?.$2;

  bool isVendorInfoFresh(String listingId, {bool all = false}) {
    final saved = _vendorInfo[_vendorInfoKey(listingId, all)];
    return saved != null &&
        DateTime.now().difference(saved.$1) < vendorInfoFresh;
  }

  Future<VendorInfo> fetchVendorInfo(String listingId, {bool all = false}) =>
      _vendorInfoLoading[_vendorInfoKey(listingId, all)] ??= _loadVendorInfo(
        listingId,
        all,
      );

  Future<VendorInfo> _loadVendorInfo(String listingId, bool all) async {
    final key = _vendorInfoKey(listingId, all);
    try {
      final data = await api.get(
        '/api/listings/$listingId/vendor${all ? '?all=1' : ''}',
      );
      final info = VendorInfo.fromJson(data);
      _vendorInfo[key] = (DateTime.now(), info);
      return info;
    } finally {
      _vendorInfoLoading.remove(key);
    }
  }

  // The stall page for the stall selling [listingId].
  Future<StallDetails> fetchStall(String listingId) async =>
      StallDetails.fromJson(await api.get('/api/listings/$listingId/stall'));

  // Starts loading early, for example when a card is touched; the pane shows
  // any error itself.
  void prefetchVendorInfo(String listingId, {bool all = false}) {
    if (isVendorInfoFresh(listingId, all: all)) return;
    fetchVendorInfo(listingId, all: all).ignore();
  }

  Future<Listing> create({
    required String title,
    required String description,
    required String category,
    required bool isHalal,
    required double originalPrice,
    required double discountedPrice,
    required int quantityAvailable,
    required DateTime pickupStart,
    required DateTime pickupEnd,
    required List<String> allergens,
    required List<String> otherAllergens,
    ListingRepeat? repeat,
  }) async {
    final data = await api.post(
      '/api/listings',
      body: {
        'title': title,
        if (description.isNotEmpty) 'description': description,
        'category': category,
        'isHalal': isHalal,
        'originalPrice': originalPrice,
        'discountedPrice': discountedPrice,
        'quantityAvailable': quantityAvailable,
        'pickupStart': pickupStart.toUtc().toIso8601String(),
        'pickupEnd': pickupEnd.toUtc().toIso8601String(),
        'allergens': allergens,
        'otherAllergens': otherAllergens,
        'repeat': ?repeat?.toJson(),
      },
    );
    return Listing.fromJson(data['listing'] as Map<String, dynamic>);
  }

  // Null turns repeating off.
  Future<Listing> setRepeat(String id, ListingRepeat? repeat) async {
    final data = await api.put(
      '/api/listings/$id/repeat',
      body: repeat?.toJson() ?? {'days': <int>[]},
    );
    return Listing.fromJson(data['listing'] as Map<String, dynamic>);
  }

  Future<List<Listing>> fetchMine() async {
    final data = await api.get('/api/listings/mine');
    return [
      for (final item in data['listings'] as List)
        Listing.fromJson(item as Map<String, dynamic>),
    ];
  }

  OwnListing _ownListing(dynamic data) => OwnListing(
    listing: Listing.fromJson(data['listing'] as Map<String, dynamic>),
    pastSold: data['pastSold'] as int? ?? 0,
    activeOrderCount: data['activeOrderCount'] as int? ?? 0,
    unpaidOrderCount: data['unpaidOrderCount'] as int? ?? 0,
  );

  Future<OwnListing> fetchMineOne(String id) async =>
      _ownListing(await api.get('/api/listings/mine/$id'));

  // The vendor's own sales figures for a period.
  Future<SalesSummary> fetchSales(SalesPeriod period) async =>
      SalesSummary.fromJson(
        period,
        await api.get('/api/listings/mine/sales?period=${period.query}')
            as Map<String, dynamic>,
      );

  // Earlier rounds of one of the vendor's own listings (30 days).
  Future<PreviouslySold> fetchPreviouslySold(String id) async {
    final data = await api.get('/api/listings/mine/$id/sales');
    return PreviouslySold.fromJson(
      data['previouslySold'] as Map<String, dynamic>? ?? const {},
    );
  }

  // Saves the finished round on the server and puts the listing back on sale.
  Future<OwnListing> relist({
    required String id,
    required int quantityAvailable,
    required DateTime pickupStart,
    required DateTime pickupEnd,
    bool paused = false,
  }) async => _ownListing(
    await api.post(
      '/api/listings/$id/relist',
      body: {
        'quantityAvailable': quantityAvailable,
        'pickupStart': pickupStart.toUtc().toIso8601String(),
        'pickupEnd': pickupEnd.toUtc().toIso8601String(),
        'paused': paused,
      },
    ),
  );

  // Sets stock only if it still equals expectedQuantity on the server;
  // otherwise throws StockChangedException with the listing as it is now.
  Future<Listing> updateStock({
    required String id,
    required int quantity,
    required int expectedQuantity,
  }) async {
    try {
      final data = await api.patch(
        '/api/listings/$id/stock',
        body: {'quantity': quantity, 'expectedQuantity': expectedQuantity},
      );
      return Listing.fromJson(data['listing'] as Map<String, dynamic>);
    } on ApiException catch (e) {
      if (e.code != StockChangedException.code) rethrow;
      throw StockChangedException(e.message, (await fetchMineOne(id)).listing);
    }
  }

  // Stock changes only if it still equals expectedQuantity on the server;
  // otherwise throws StockChangedException with the listing as it is now.
  Future<Listing> update({
    required String id,
    required String title,
    required String description,
    required String category,
    required bool isHalal,
    required double originalPrice,
    required double discountedPrice,
    required int quantityAvailable,
    required int expectedQuantity,
    required DateTime pickupStart,
    required DateTime pickupEnd,
    required List<String> allergens,
    required List<String> otherAllergens,
  }) async {
    try {
      final data = await api.patch(
        '/api/listings/$id',
        body: {
          'title': title,
          'description': description,
          'category': category,
          'isHalal': isHalal,
          'originalPrice': originalPrice,
          'discountedPrice': discountedPrice,
          'quantityAvailable': quantityAvailable,
          'expectedQuantity': expectedQuantity,
          'pickupStart': pickupStart.toUtc().toIso8601String(),
          'pickupEnd': pickupEnd.toUtc().toIso8601String(),
          'allergens': allergens,
          'otherAllergens': otherAllergens,
        },
      );
      return Listing.fromJson(data['listing'] as Map<String, dynamic>);
    } on ApiException catch (e) {
      if (e.code != StockChangedException.code) rethrow;
      throw StockChangedException(e.message, (await fetchMineOne(id)).listing);
    }
  }

  Future<void> delete(String id) => api.delete('/api/listings/$id');

  Listing _listing(dynamic data) =>
      Listing.fromJson(data['listing'] as Map<String, dynamic>);

  Future<Listing> setPhoto(
    String id, {
    required List<int> bytes,
    required String filename,
    required PhotoCrop crop,
  }) async => _listing(
    await api.putFile(
      '/api/listings/$id/photo',
      field: 'photo',
      bytes: bytes,
      filename: filename,
      fields: crop.toFormFields(),
    ),
  );

  Future<Listing> reframePhoto(String id, PhotoCrop crop) async => _listing(
    await api.patch('/api/listings/$id/photo', body: {'crop': crop.toJson()}),
  );

  Future<Listing> removePhoto(String id) async =>
      _listing(await api.delete('/api/listings/$id/photo'));

  Future<Listing> setPaused(String id, {required bool paused}) async {
    final data = await api.patch(
      '/api/listings/$id/availability',
      body: {'paused': paused},
    );
    return Listing.fromJson(data['listing'] as Map<String, dynamic>);
  }

  Future<AllergenSuggestion> suggestAllergens({
    required String title,
    required String description,
  }) async {
    final data = await api.post(
      '/api/listings/allergen-suggestions',
      body: {
        'title': title,
        if (description.isNotEmpty) 'description': description,
      },
    );
    return AllergenSuggestion(
      allergens: [for (final item in data['allergens'] as List) item as String],
      otherAllergens: [
        for (final item in data['otherAllergens'] as List? ?? const [])
          item as String,
      ],
    );
  }
}
