import 'package:flutter_secure_storage/flutter_secure_storage.dart';

// Whether SaveSpoon may use the phone's location, the customer's own choice
// on top of Android's permission. On until they switch it off.
abstract class LocationChoice {
  Future<bool> load();
  Future<void> save(bool use);
}

// Kept on the phone.
class SecureLocationChoice implements LocationChoice {
  const SecureLocationChoice();

  static const String _key = 'use_location';
  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  @override
  Future<bool> load() async {
    try {
      return await _storage.read(key: _key) != '0';
    } on Object {
      return true;
    }
  }

  @override
  Future<void> save(bool use) async {
    try {
      await _storage.write(key: _key, value: use ? '1' : '0');
    } on Object {
      // Not kept: the choice still holds until the app closes.
    }
  }
}

// For tests: starts on, forgets on restart.
class MemoryLocationChoice implements LocationChoice {
  MemoryLocationChoice([this._use = true]);

  bool _use;

  @override
  Future<bool> load() async => _use;

  @override
  Future<void> save(bool use) async => _use = use;
}
