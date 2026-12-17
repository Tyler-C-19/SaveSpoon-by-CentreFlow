import '../../profile/domain/photo_crop.dart';

// A stall photo, framed 4:3 like listing photos. Customers get the framed
// pictures only; the vendor's own copy also has what reframing needs.
class StallPhoto {
  const StallPhoto({
    required this.url,
    required this.thumbUrl,
    this.id,
    this.originalUrl,
    this.crop,
  });

  static const int max = 3;

  static StallPhoto? fromJson(Object? json) {
    if (json is! Map) return null;
    final url = json['url'];
    if (url is! String) return null;
    final thumb = json['thumbUrl'];
    return StallPhoto(
      id: json['id'] as String?,
      url: url,
      thumbUrl: thumb is String ? thumb : url,
      originalUrl: json['originalUrl'] as String?,
      crop: PhotoCrop.fromJson(json['crop']),
    );
  }

  static List<StallPhoto> listFrom(Object? json) => [
    if (json is List)
      for (final item in json) ?StallPhoto.fromJson(item),
  ];

  final String? id;
  final String url;
  final String thumbUrl;
  final String? originalUrl;
  final PhotoCrop? crop;

  bool get canReframe => id != null && originalUrl != null;
}
