import 'package:flutter_test/flutter_test.dart';
import 'package:savespoon/features/map/data/location_choice.dart';
import 'package:savespoon/features/map/data/position_source.dart';
import 'package:savespoon/features/map/presentation/providers/user_location_provider.dart';
import 'package:savespoon/features/seller_profile/domain/geo_point.dart';

import 'helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'switched off, location acts as not allowed and is remembered',
    () async {
      final choice = MemoryLocationChoice();
      final source = FakePositionSource(
        access: LocationAccess.allowed,
        last: GeoPoint.utmSkudai,
      );
      final location = UserLocationProvider(source, choice: choice);
      addTearDown(location.dispose);
      await location.locate();
      expect(location.access, LocationAccess.allowed);
      expect(location.position, isNotNull);

      await location.setEnabled(false);
      expect(location.access, LocationAccess.denied);
      expect(location.phoneAccess, LocationAccess.allowed);
      expect(location.position, isNull);
      expect(await choice.load(), isFalse);

      // Asking again (Turn On, the map) switches it back on.
      await location.askPermission();
      expect(location.enabled, isTrue);
      expect(location.access, LocationAccess.allowed);
      expect(await choice.load(), isTrue);
    },
  );

  test('a saved Off is read when it starts', () async {
    final source = FakePositionSource(access: LocationAccess.allowed);
    final location = UserLocationProvider(
      source,
      choice: MemoryLocationChoice(false),
    )..start();
    addTearDown(location.dispose);
    await Future<void>.delayed(Duration.zero);
    await location.refreshIfAllowed();
    expect(location.enabled, isFalse);
    expect(location.access, LocationAccess.denied);
  });
}
