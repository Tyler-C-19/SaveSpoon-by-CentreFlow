import 'geo_point.dart';
import 'stall_photo.dart';
import 'verification.dart';

class VendorProfile {
  const VendorProfile({
    required this.businessName,
    required this.phone,
    required this.address,
    required this.description,
    required this.pin,
    this.placeId,
    this.photos = const [],
    this.verification = VerificationStatus.waiting,
    this.verificationReason,
    this.verificationReasonCode,
    this.verificationChangedAt,
    this.acceptsCard = false,
  });

  factory VendorProfile.fromJson(Map<String, dynamic> json) {
    final coordinates = json['location']['coordinates'] as List;
    return VendorProfile(
      businessName: json['stallName'] as String,
      phone: json['phone'] as String? ?? '',
      address: json['address'] as String? ?? '',
      description: json['description'] as String? ?? '',
      // Stored as [lng, lat].
      pin: GeoPoint(
        (coordinates[1] as num).toDouble(),
        (coordinates[0] as num).toDouble(),
      ),
      placeId: json['placeId'] as String?,
      photos: StallPhoto.listFrom(json['photos']),
      verification: VerificationStatus.from(json['verificationStatus']),
      verificationReason: json['verificationReason'] as String?,
      verificationReasonCode: json['verificationReasonCode'] as String?,
      verificationChangedAt: json['verificationChangedAt'] as String?,
      acceptsCard: json['acceptsCard'] == true,
    );
  }

  final String businessName;
  final String phone;
  final String address;
  final String description;
  final GeoPoint pin;
  final String? placeId;
  final List<StallPhoto> photos;
  final VerificationStatus verification;
  // The reason shown when the stall isn't verified.
  final String? verificationReason;
  // Which reason it was, so the app knows whether editing can fix it.
  final String? verificationReasonCode;
  // When the status last changed, as the server sent it. Tells one
  // verification apart from a later one.
  final String? verificationChangedAt;
  // Card payments in the app. Pay at Pickup is always accepted.
  final bool acceptsCard;
}
