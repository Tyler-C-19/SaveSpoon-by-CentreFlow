import '../../listings/domain/listing.dart';
import 'vendor_info.dart';

// The stall page: the stall, its best sellers and everything it has on sale.
class StallDetails {
  const StallDetails({
    required this.vendor,
    this.bestSellers = const [],
    this.listings = const [],
  });

  factory StallDetails.fromJson(Map<String, dynamic> json) {
    List<Listing> read(String key) => [
      for (final item in json[key] as List? ?? const [])
        Listing.fromJson(item as Map<String, dynamic>),
    ];
    return StallDetails(
      vendor: VendorInfo.fromJson(json),
      bestSellers: read('bestSellers'),
      listings: read('listings'),
    );
  }

  final VendorInfo vendor;
  // Up to 3, most sold first. For now from today's round only (soldCount).
  final List<Listing> bestSellers;
  // Every item on sale now, newest first.
  final List<Listing> listings;
}
