import 'package:flutter_secure_storage/flutter_secure_storage.dart';

// Whether an account has seen the intro on this phone.
abstract class IntroStore {
  Future<bool> seen(String accountId);
  Future<void> markSeen(String accountId);
}

// Kept on the phone only, per account.
class SecureIntroStore implements IntroStore {
  const SecureIntroStore();

  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  String _key(String accountId) => 'intro_seen_$accountId';

  @override
  Future<bool> seen(String accountId) async {
    try {
      return await _storage.read(key: _key(accountId)) == '1';
    } on Object {
      // Unreadable storage shouldn't keep showing the intro.
      return true;
    }
  }

  @override
  Future<void> markSeen(String accountId) async {
    try {
      await _storage.write(key: _key(accountId), value: '1');
    } on Object {
      return;
    }
  }
}

class MemoryIntroStore implements IntroStore {
  MemoryIntroStore([Iterable<String> seen = const []]) : _seen = {...seen};

  final Set<String> _seen;

  @override
  Future<bool> seen(String accountId) async => _seen.contains(accountId);

  @override
  Future<void> markSeen(String accountId) async => _seen.add(accountId);
}
