import 'package:flutter/foundation.dart';

import '../data/intro_store.dart';

enum IntroStage { checking, intro, tour, welcome, done }

// Shows the intro once per account on this phone, then the navigation tour
// and a welcome. Profile's Take the App Tour runs the tour alone again: the
// intro and the welcome are for the first time only.
class IntroController extends ChangeNotifier {
  IntroController(this.store);

  final IntroStore store;

  String? _account;
  IntroStage _stage = IntroStage.checking;
  String? _openAfter;
  bool _replaying = false;

  // A page a checklist step asked for, opened once the welcome ends.
  String? takeOpenAfter() {
    final route = _openAfter;
    _openAfter = null;
    return route;
  }

  IntroStage stage(String accountId) =>
      accountId == _account ? _stage : IntroStage.checking;

  Future<void> check(String accountId) async {
    if (accountId == _account) return;
    _account = accountId;
    _stage = IntroStage.checking;
    final seen = await store.seen(accountId);
    if (_account != accountId) return;
    _set(seen ? IntroStage.done : IntroStage.intro);
  }

  // Skip or the last page: the intro won't show again on this phone.
  Future<void> finishIntro({String? openAfter}) async {
    final account = _account;
    if (account == null) return;
    _openAfter = openAfter;
    _set(IntroStage.tour);
    await store.markSeen(account);
  }

  void finishTour() {
    final replayed = _replaying;
    _replaying = false;
    _set(replayed ? IntroStage.done : IntroStage.welcome);
  }

  void finishWelcome() => _set(IntroStage.done);

  void replay() {
    _replaying = true;
    _set(IntroStage.tour);
  }

  void _set(IntroStage stage) {
    if (stage == _stage) return;
    _stage = stage;
    notifyListeners();
  }
}
