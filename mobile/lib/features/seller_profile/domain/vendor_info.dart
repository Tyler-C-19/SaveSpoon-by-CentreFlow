import '../../listings/domain/listing.dart';
import 'geo_point.dart';
import 'stall_photo.dart';

// The server sends coordinates as [lng, lat].
GeoPoint? geoPointFrom(Object? value) {
  if (value is! List || value.length != 2) return null;
  final [lng, lat] = value;
  if (lng is! num || lat is! num) return null;
  return GeoPoint(lat.toDouble(), lng.toDouble());
}

// What customers see about a stall.
class VendorInfo {
  const VendorInfo({
    required this.stallName,
    this.description,
    this.address,
    this.phone,
    this.photoUrl,
    this.location,
    this.placeId,
    this.photos = const [],
    this.otherListings = const [],
    this.verified = false,
    this.ratingAverage,
    this.ratingCount = 0,
  });

  factory VendorInfo.fromJson(Map<String, dynamic> json) {
    final vendor = json['vendor'] as Map<String, dynamic>;
    return VendorInfo(
      stallName: vendor['stallName'] as String,
      description: vendor['description'] as String?,
      address: vendor['address'] as String?,
      phone: vendor['phone'] as String?,
      photoUrl: vendor['photoUrl'] as String?,
      location: geoPointFrom(vendor['location']),
      placeId: vendor['placeId'] as String?,
      photos: StallPhoto.listFrom(vendor['photos']),
      verified: vendor['verified'] == true,
      ratingAverage: (vendor['ratingAverage'] as num?)?.toDouble(),
      ratingCount: vendor['ratingCount'] as int? ?? 0,
      otherListings: [
        for (final item in json['otherListings'] as List? ?? const [])
          Listing.fromJson(item as Map<String, dynamic>),
      ],
    );
  }

  final String stallName;
  final String? description;
  final String? address;
  final String? phone;
  final String? photoUrl;
  final GeoPoint? location;
  final String? placeId;
  // Up to 3 stall photos, in the vendor's order.
  final List<StallPhoto> photos;
  // Up to 4 of the stall's other listings on sale now.
  final List<Listing> otherListings;
  // SaveSpoon verified the stall: shows the green badge.
  final bool verified;
  // From customers' ratings of collected orders; who rated is never sent.
  final double? ratingAverage;
  final int ratingCount;
}
