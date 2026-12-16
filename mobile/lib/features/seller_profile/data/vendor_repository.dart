import '../../../core/network/api_client.dart';
import '../../profile/domain/photo_crop.dart';
import '../domain/geo_point.dart';
import '../domain/stall_photo.dart';

class PlaceSuggestion {
  const PlaceSuggestion({required this.placeId, required this.text});

  final String placeId;
  final String text;
}

class VendorRepository {
  VendorRepository(this.api);

  final ApiClient api;

  Future<void> createProfile({
    required String businessName,
    required String phone,
    required String address,
    required String description,
    required GeoPoint pin,
    String? placeId,
  }) => api.post(
    '/api/vendors/me',
    body: {
      'stallName': businessName,
      'phone': phone,
      'address': address,
      if (description.isNotEmpty) 'description': description,
      'location': pin.toGeoJson(),
      'placeId': ?placeId,
    },
  );

  // Returns how many listings had their location updated.
  Future<int> updateProfile({
    required String businessName,
    required String phone,
    required String address,
    required String description,
    required GeoPoint pin,
    String? placeId,
    bool? acceptsCard,
  }) async {
    final data = await api.put(
      '/api/vendors/me',
      body: {
        'stallName': businessName,
        'phone': phone,
        'address': address,
        'description': description,
        'location': pin.toGeoJson(),
        'placeId': ?placeId,
        'acceptsCard': ?acceptsCard,
      },
    );
    return data['listingsUpdated'] as int? ?? 0;
  }

  Future<String> fetchDescription() async {
    final data = await api.get('/api/vendors/me');
    return data['vendor']['description'] as String? ?? '';
  }

  Future<void> updateDescription(String description) =>
      api.patch('/api/vendors/me', body: {'description': description});

  // Stall photos (up to 3). Each call saves at once and returns them all, in order.
  static List<StallPhoto> _photos(dynamic data) =>
      StallPhoto.listFrom(data['photos']);

  Future<List<StallPhoto>> fetchStallPhotos() async =>
      _photos(await api.get('/api/vendors/me/photos'));

  Future<List<StallPhoto>> addStallPhoto({
    required List<int> bytes,
    required String filename,
    required PhotoCrop crop,
  }) async => _photos(
    await api.putFile(
      '/api/vendors/me/photos',
      method: 'POST',
      field: 'photo',
      bytes: bytes,
      filename: filename,
      fields: crop.toFormFields(),
    ),
  );

  // A new photo in place of [id], keeping its position.
  Future<List<StallPhoto>> replaceStallPhoto(
    String id, {
    required List<int> bytes,
    required String filename,
    required PhotoCrop crop,
  }) async => _photos(
    await api.putFile(
      '/api/vendors/me/photos/$id',
      field: 'photo',
      bytes: bytes,
      filename: filename,
      fields: crop.toFormFields(),
    ),
  );

  Future<List<StallPhoto>> reframeStallPhoto(String id, PhotoCrop crop) async =>
      _photos(
        await api.patch(
          '/api/vendors/me/photos/$id',
          body: {'crop': crop.toJson()},
        ),
      );

  Future<List<StallPhoto>> removeStallPhoto(String id) async =>
      _photos(await api.delete('/api/vendors/me/photos/$id'));

  Future<List<StallPhoto>> reorderStallPhotos(List<String> ids) async =>
      _photos(
        await api.put('/api/vendors/me/photos/order', body: {'ids': ids}),
      );

  // Re-verify: a rejected stall goes back into the queue for checking, once
  // per rejection. Sends {}: the server refuses a body of null.
  Future<void> requestReverify() =>
      api.post('/api/vendors/me/reverify', body: const {});

  Future<List<PlaceSuggestion>> searchPlaces(
    String query,
    String sessionToken,
  ) async {
    final q = Uri.encodeQueryComponent(query);
    final data = await api.get(
      '/api/places/suggestions?q=$q&sessionToken=$sessionToken',
    );
    return [
      for (final item in data['suggestions'] as List)
        PlaceSuggestion(
          placeId: item['placeId'] as String,
          text: item['text'] as String,
        ),
    ];
  }

  Future<GeoPoint> placeLocation(String placeId, String sessionToken) async {
    final id = Uri.encodeComponent(placeId);
    final data = await api.get(
      '/api/places/$id/location?sessionToken=$sessionToken',
    );
    final location = data['location'];
    return GeoPoint(
      (location['lat'] as num).toDouble(),
      (location['lng'] as num).toDouble(),
    );
  }
}
