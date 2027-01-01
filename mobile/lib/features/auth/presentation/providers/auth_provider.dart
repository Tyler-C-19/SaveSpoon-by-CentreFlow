import 'package:flutter/foundation.dart';

import '../../../../core/network/api_client.dart';
import '../../data/auth_repository.dart';
import '../../data/google_auth_service.dart';
import '../../domain/auth_user.dart';

enum AuthStatus { unknown, authenticated, unauthenticated }

class AuthProvider extends ChangeNotifier {
  AuthRepository? _repository;

  AuthStatus _status = AuthStatus.unknown;
  AuthUser? _user;

  AuthStatus get status => _status;
  AuthUser? get user => _user;

  // The server's reason for signing this phone out, such as a suspension.
  // Shown on the Account Suspended screen, not again on the login page: a
  // new sign-in attempt gets the server's message itself.
  String? _signedOutMessage;
  String? get signedOutMessage => _signedOutMessage;

  // The Account Suspended screen shows once, before the login page.
  bool _suspendedNotice = false;
  bool get showSuspendedNotice => _suspendedNotice;

  AuthRepository get repository => _repository!;

  late GoogleAuthService _google;

  // Runs before logging out, while the session still works.
  Future<void> Function()? beforeLogout;

  void attach(AuthRepository repository, GoogleAuthService google) {
    _repository = repository;
    _google = google;
  }

  Future<GoogleProfile?> signInWithGoogle() async {
    final idToken = await _google.getIdToken();
    if (idToken == null) return null;

    final profile = await repository.googleSignIn(idToken);
    if (profile != null) return profile;

    final user = await repository.readCachedUser();
    _setSignedIn(user!);
    return null;
  }

  Future<void> completeGoogleSignUp({
    required GoogleProfile profile,
    required String role,
    required String phone,
    required bool acceptedTerms,
  }) async => _setSignedIn(
    await repository.completeGoogleSignUp(
      idToken: profile.idToken,
      role: role,
      phone: phone,
      acceptedTerms: acceptedTerms,
    ),
  );

  Future<void> restoreSession() async {
    if (!await repository.hasSession()) {
      return _setSignedOut();
    }
    final cached = await repository.readCachedUser();
    if (cached != null) _setSignedIn(cached);
    try {
      final user = await repository.fetchCurrentUser();
      if (cached == null || _status == AuthStatus.authenticated) {
        _setSignedIn(user);
      }
    } on ApiException catch (e) {
      if (e.statusCode == 401) return _clearAndSignOut();
      // Keep the session when offline.
      if (cached == null) _setSignedOut();
    }
  }

  Future<void> login(String email, String password) async =>
      _setSignedIn(await repository.login(email, password));

  Future<void> verifyEmail(String email, String code) async =>
      _setSignedIn(await repository.verifyEmail(email, code));

  Future<void> markVendorProfileSaved() async {
    final updated = _user!.withVendorProfile();
    await repository.cacheUser(updated);
    _setSignedIn(updated);
  }

  Future<void> updateUser(AuthUser user) async {
    await repository.cacheUser(user);
    _setSignedIn(user);
  }

  Future<void> replaceToken(String token) => repository.replaceToken(token);

  bool _loggingOut = false;

  Future<void> logout() async {
    _loggingOut = true;
    try {
      await beforeLogout?.call();
    } catch (e) {
      debugPrint('Before logout failed: $e');
    }
    try {
      await _clearAndSignOut();
    } finally {
      _loggingOut = false;
    }
    try {
      await _google.signOut();
    } catch (e) {
      debugPrint('Google sign-out skipped: $e');
    }
  }

  // Asks the server whether this session still works; a refused one signs out
  // through the API client. Offline, nothing changes.
  Future<void> checkSession() async {
    if (_status != AuthStatus.authenticated) return;
    try {
      await repository.fetchCurrentUser();
    } on ApiException catch (e) {
      debugPrint('Session check failed: ${e.message}');
    }
  }

  void handleSuspended(String message) {
    _signedOutMessage = message;
    _suspendedNotice = true;
  }

  void dismissSuspendedNotice() {
    if (!_suspendedNotice) return;
    _suspendedNotice = false;
    _signedOutMessage = null;
    notifyListeners();
  }

  void clearSignedOutMessage() {
    _signedOutMessage = null;
    _suspendedNotice = false;
  }

  static const sessionEndedMessage =
      'Your session has ended. Log in again to continue.';

  void handleSessionExpired() {
    // A deleted account's session is refused while it logs out.
    if (_status == AuthStatus.unauthenticated || _loggingOut) return;
    if (!_suspendedNotice) _signedOutMessage = sessionEndedMessage;
    _clearAndSignOut();
  }

  Future<void> _clearAndSignOut() async {
    await repository.clearSession();
    _setSignedOut();
  }

  void _setSignedIn(AuthUser user) {
    if (!user.canUseMobileApp) {
      _clearAndSignOut();
      return;
    }
    _user = user;
    _status = AuthStatus.authenticated;
    notifyListeners();
  }

  void _setSignedOut() {
    _user = null;
    _status = AuthStatus.unauthenticated;
    notifyListeners();
  }
}
