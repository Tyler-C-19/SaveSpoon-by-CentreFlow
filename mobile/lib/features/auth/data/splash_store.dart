import 'package:flutter_secure_storage/flutter_secure_storage.dart';

// Whether this phone has already played the full splash.
abstract class SplashStore {
  Future<bool> seen();
  Future<void> markSeen();
}

// Cleared with the app's data, so a reset plays the full splash again.
class SecureSplashStore implements SplashStore {
  const SecureSplashStore();

  static const String _key = 'full_splash_seen';

  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  @override
  Future<bool> seen() async {
    try {
      return await _storage.read(key: _key) == '1';
    } on Object {
      // Unreadable storage shouldn't replay the long splash every launch.
      return true;
    }
  }

  @override
  Future<void> markSeen() async {
    try {
      await _storage.write(key: _key, value: '1');
    } on Object {
      return;
    }
  }
}

class MemorySplashStore implements SplashStore {
  MemorySplashStore({this.played = false});

  bool played;

  @override
  Future<bool> seen() async => played;

  @override
  Future<void> markSeen() async => played = true;
}
