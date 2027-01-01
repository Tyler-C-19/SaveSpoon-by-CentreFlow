import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/features/auth/data/google_auth_service.dart';

class FakeGooglePlatform extends GoogleSignInPlatform {
  int starts = 0;
  bool startFails = false;

  @override
  Future<void> init(InitParameters params) async {
    starts++;
    if (startFails) throw PlatformException(code: 'unavailable');
  }

  @override
  Future<AuthenticationResults> authenticate(
    AuthenticateParameters params,
  ) async => const AuthenticationResults(
    user: GoogleSignInUserData(email: 'person@example.com', id: 'g1'),
    authenticationTokens: AuthenticationTokenData(idToken: 'google-token'),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final original = GoogleSignInPlatform.instance;
  tearDown(() => GoogleSignInPlatform.instance = original);

  test('a failed start says so, and the next try starts again', () async {
    final platform = FakeGooglePlatform()..startFails = true;
    GoogleSignInPlatform.instance = platform;
    final google = PluginGoogleAuthService();

    await expectLater(
      google.getIdToken(),
      throwsA(
        isA<ApiException>().having(
          (e) => e.message,
          'message',
          'Google sign-in failed. Try again.',
        ),
      ),
    );

    platform.startFails = false;
    expect(await google.getIdToken(), 'google-token');
    expect(platform.starts, 2);
    expect(await google.getIdToken(), 'google-token');
    expect(platform.starts, 2);
  });
}
