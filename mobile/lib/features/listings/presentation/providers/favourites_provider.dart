import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/favourites_repository.dart';

// The signed-in customer's Favourites, shared by every heart in the app.
class FavouritesProvider extends ChangeNotifier {
  FavouritesProvider(this._repository);

  final FavouritesRepository _repository;

  Set<String> _ids = {};
  // Hearts changed before the saved ones arrived; they win over that answer.
  final Map<String, bool> _early = {};
  String? _accountId;
  bool _loaded = false;
  Future<void>? _loading;
  int _changes = 0;

  bool isFavourite(String listingId) => _ids.contains(listingId);

  int get count => _ids.length;

  // Goes up whenever a heart changes, so lists of Favourites know to reload.
  int get changes => _changes;

  // Loads once per account; a different account starts again from empty.
  // After a failed load, the next call tries again and keeps the hearts.
  Future<void> ensureLoaded(String accountId) {
    if (_accountId == accountId) {
      if (_loaded) return Future.value();
      return _loading ??= _load(accountId);
    }
    _accountId = accountId;
    _loaded = false;
    _early.clear();
    // Pages ask while they build, so the hearts clear just after.
    if (_ids.isNotEmpty) {
      _ids = {};
      scheduleMicrotask(notifyListeners);
    }
    return _loading = _load(accountId);
  }

  Future<void> _load(String accountId) async {
    try {
      final ids = await _repository.fetchIds();
      if (_accountId != accountId) return;
      _ids = {...ids};
      _early.forEach((id, on) => on ? _ids.add(id) : _ids.remove(id));
      _early.clear();
      _loaded = true;
      notifyListeners();
    } catch (_) {
      // Tried again the next time a page asks.
    } finally {
      if (_accountId == accountId) _loading = null;
    }
  }

  // Changes the heart at once and puts it back if saving fails.
  Future<void> toggle(String listingId) async {
    final accountId = _accountId;
    final adding = !_ids.contains(listingId);
    _set(listingId, adding);
    if (!_loaded) _early[listingId] = adding;
    try {
      if (adding) {
        await _repository.add(listingId);
      } else {
        await _repository.remove(listingId);
      }
    } catch (_) {
      if (_accountId == accountId) {
        _early.remove(listingId);
        _set(listingId, !adding);
      }
      rethrow;
    }
  }

  void _set(String listingId, bool favourite) {
    _ids = {..._ids};
    if (favourite) {
      _ids.add(listingId);
    } else {
      _ids.remove(listingId);
    }
    _changes++;
    notifyListeners();
  }
}
