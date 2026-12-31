import 'package:flutter/foundation.dart';

abstract final class ApiConfig {
  // Override with --dart-define=API_BASE_URL=...
  // Release builds use the hosted server, debug builds the emulator's view of this computer.
  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: kReleaseMode
        ? 'https://api.savespoon.com'
        : 'http://10.0.2.2:5000',
  );

  static const String googleServerClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
    defaultValue: '787774110113-di4nmv9tmpplmdt87efoqamk23515vab.apps.googleusercontent.com',
  );

  // The free hosted server can take up to a minute to start after sleeping.
  static const Duration requestTimeout = Duration(seconds: 75);

  // Any request still waiting after slowAfter shows "Waking up the server";
  // after longWaitAfter it says the wait is taking longer than usual.
  static const Duration slowAfter = Duration(seconds: 6);

  static const Duration longWaitAfter = Duration(seconds: 15);

  // The server sleeps after 15 quiet minutes. One that answered this recently is
  // awake, so a slow request then only shows the longer-than-usual message.
  static const Duration awakeFor = Duration(minutes: 10);
}
