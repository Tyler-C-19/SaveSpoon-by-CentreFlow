import '../../profile/domain/photo_crop.dart';
import '../../seller_profile/domain/geo_point.dart';
import '../../seller_profile/domain/vendor_info.dart';
import 'listing_repeat.dart';
import '../../../core/utils/money_format.dart';

// Keep in sync with backend listingOptions.js.
abstract final class ListingOptions {
  static const List<String> categories = [
    'Rice',
    'Noodles',
    'Desserts',
    'Snacks',
    'Drinks',
    'Other',
  ];

  static const List<String> allergens = [
    'egg',
    'milk',
    'gluten',
    'soy',
    'peanut',
    'fish',
    'shellfish',
    'sesame',
    'coconut',
    'belacan',
  ];

  static const int lowStockLimit = 5;
  static const Duration endingSoonWindow = Duration(hours: 1);
  static const Duration newWindow = Duration(hours: 1);
  static const int sellingFastMinSold = 3;
  static const double sellingFastMinShare = 0.3;
}

enum ListingBadge { lowStock, sellingFast, endingSoon, isNew }

String allergenLabel(String value) =>
    '${value[0].toUpperCase()}${value.substring(1)}';

String moneyLabel(double value) => formatMoney(value);

class Listing {
  const Listing({
    required this.id,
    required this.title,
    required this.originalPrice,
    required this.discountedPrice,
    required this.quantityAvailable,
    required this.pickupStart,
    required this.pickupEnd,
    required this.allergens,
    required this.otherAllergens,
    required this.status,
    this.description,
    this.category,
    this.isHalal,
    this.stallName,
    this.createdAt,
    this.soldCount = 0,
    this.pickupAddress,
    this.listedAt,
    this.imageUrl,
    this.imageThumbUrl,
    this.imageOriginalUrl,
    this.imageCrop,
    this.pickupLocation,
    this.pickupPlaceId,
    this.vendorPhone,
    this.acceptsCard = false,
    this.repeat,
    this.removedReason,
    this.vendorSuspended = false,
  });

  // Listing photos are framed 4:3.
  static const double photoAspect = 4 / 3;

  factory Listing.fromJson(Map<String, dynamic> json) => Listing(
    id: json['_id'] as String,
    title: json['title'] as String,
    description: json['description'] as String?,
    category: json['category'] as String?,
    isHalal: json['isHalal'] as bool?,
    originalPrice: (json['originalPrice'] as num).toDouble(),
    discountedPrice: (json['discountedPrice'] as num).toDouble(),
    quantityAvailable: json['quantityAvailable'] as int,
    pickupStart: DateTime.parse(json['pickupStart'] as String).toLocal(),
    pickupEnd: DateTime.parse(json['pickupEnd'] as String).toLocal(),
    allergens: [for (final item in json['allergens'] as List) item as String],
    otherAllergens: [
      for (final item in json['otherAllergens'] as List? ?? const [])
        item as String,
    ],
    status: json['status'] as String,
    stallName: json['stallName'] as String?,
    createdAt: json['createdAt'] == null
        ? null
        : DateTime.parse(json['createdAt'] as String).toLocal(),
    soldCount: json['soldCount'] as int? ?? 0,
    pickupAddress: json['pickupAddress'] as String?,
    listedAt: json['listedAt'] == null
        ? null
        : DateTime.parse(json['listedAt'] as String).toLocal(),
    imageUrl: json['imageUrl'] as String?,
    imageThumbUrl: json['imageThumbUrl'] as String?,
    imageOriginalUrl: json['imageOriginalUrl'] as String?,
    imageCrop: PhotoCrop.fromJson(json['imageCrop']),
    pickupLocation: geoPointFrom(json['pickupLocation'] ?? json['location']),
    pickupPlaceId: json['pickupPlaceId'] as String?,
    vendorPhone: json['vendorPhone'] as String?,
    acceptsCard: json['acceptsCard'] == true,
    repeat: ListingRepeat.fromJson(json['repeat']),
    removedReason: json['removedReason'] as String?,
    vendorSuspended: json['vendorSuspended'] == true,
  );

  final String id;
  final String title;
  final String? description;
  final String? category;
  final bool? isHalal;
  final double originalPrice;
  final double discountedPrice;
  final int quantityAvailable;
  final DateTime pickupStart;
  final DateTime pickupEnd;
  final List<String> allergens;
  final List<String> otherAllergens;
  final String status;
  final String? stallName;
  final DateTime? createdAt;
  final int soldCount;
  final String? pickupAddress;
  // When this round went on sale; relisting moves it forward.
  final DateTime? listedAt;
  // The framed photo (up to 1024 px) and a smaller copy for cards.
  final String? imageUrl;
  final String? imageThumbUrl;
  // Vendor only: the stored original and its framing, for re-framing.
  final String? imageOriginalUrl;
  final PhotoCrop? imageCrop;
  // The stall's pin; the contact number is on the details page only.
  final GeoPoint? pickupLocation;
  final String? pickupPlaceId;
  final String? vendorPhone;
  // The stall takes card payments in the app; sent on Food Details.
  final bool acceptsCard;
  // Vendor only: the days a new round goes on sale by itself.
  final ListingRepeat? repeat;
  // Vendor only: why SaveSpoon removed it, when status is removed.
  final String? removedReason;

  // Vendor only: hidden from customers while the account's suspension waits
  // for its current orders, or while it is suspended.
  final bool vendorSuspended;

  static const removedLabel = 'Removed by SaveSpoon';
  static const hiddenLabel = 'Hidden by SaveSpoon';
  static const hiddenMessage =
      'Your account is being suspended once your current orders are '
      'completed, so this listing is hidden from customers.\n\n'
      'Please complete your existing orders as planned.\n\n'
      'If you think this is a mistake, email support@savespoon.com to '
      'appeal.';

  bool get isRemoved => status == 'removed';

  String get removedMessage {
    final reason = removedReason?.trim().replaceFirst(RegExp(r'[.!]+$'), '');
    return reason == null || reason.isEmpty
        ? 'SaveSpoon removed this listing.'
        : 'SaveSpoon removed this listing: $reason.';
  }

  String? get cardImageUrl => imageThumbUrl ?? imageUrl;

  bool get canReframePhoto => imageOriginalUrl != null && imageCrop != null;

  int get savePercent =>
      ((originalPrice - discountedPrice) / originalPrice * 100).round();

  ListingBadge? badgeAt(DateTime time) {
    if (!isAvailableAt(time)) return null;
    if (isLowStock) return ListingBadge.lowStock;
    if (isSellingFast) return ListingBadge.sellingFast;
    if (pickupEnd.difference(time) <= ListingOptions.endingSoonWindow) {
      return ListingBadge.endingSoon;
    }
    final created = createdAt;
    if (created != null &&
        time.difference(created) <= ListingOptions.newWindow) {
      return ListingBadge.isNew;
    }
    return null;
  }

  String? unlistedLabelAt(DateTime time) {
    if (isAvailableAt(time)) return null;
    if (isRemoved) return removedLabel;
    if (vendorSuspended) return hiddenLabel;
    if (isPaused && pickupEnd.isAfter(time)) return 'Unlisted - Turned Off';
    if (quantityAvailable <= 0 || status == 'sold_out') {
      return 'Unlisted - No Stock';
    }
    if (!pickupEnd.isAfter(time)) return 'Unlisted - Pickup Ended';
    return 'Unlisted';
  }

  bool isAvailableAt(DateTime time) =>
      status == 'active' &&
      !vendorSuspended &&
      quantityAvailable > 0 &&
      pickupEnd.isAfter(time);

  bool get isPaused => status == 'paused';

  // Stock and the on/off switch can change only until pickup ends.
  bool canChangeAt(DateTime time) =>
      (status == 'active' || isPaused) && pickupEnd.isAfter(time);

  bool canRelistAt(DateTime time) => !isRemoved && !pickupEnd.isAfter(time);

  bool get isLowStock =>
      quantityAvailable > 0 &&
      quantityAvailable <= ListingOptions.lowStockLimit;

  bool get isSellingFast =>
      quantityAvailable > ListingOptions.lowStockLimit &&
      soldCount >= ListingOptions.sellingFastMinSold &&
      soldCount / (soldCount + quantityAvailable) >=
          ListingOptions.sellingFastMinShare;

  String unavailableMessageAt(DateTime time) {
    if (!pickupEnd.isAfter(time)) return 'Pickup for $title has ended.';
    if (quantityAvailable <= 0 || status == 'sold_out') {
      return 'Sorry, $title has just sold out.';
    }
    return 'This item is no longer available.';
  }

  String get lowStockLabel => 'Only $quantityAvailable left!';

  String get allergenSummary {
    final names = [...allergens.map(allergenLabel), ...otherAllergens];
    return names.isEmpty ? 'None declared' : names.join(', ');
  }
}
