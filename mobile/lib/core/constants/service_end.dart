import 'api_config.dart';

// The savespoon.com address expires on this day and may then belong to someone
// else, so the app stops using it. Copies with their own server carry on.
abstract final class ServiceEnd {
  // Midnight in Malaysia at the start of 9 November 2027.
  static final DateTime date = DateTime.utc(2027, 11, 8, 16);

  static bool reached({String baseUrl = ApiConfig.baseUrl, DateTime? now}) {
    final host = Uri.parse(baseUrl).host;
    final ours = host == 'savespoon.com' || host.endsWith('.savespoon.com');
    return ours && !(now ?? DateTime.now()).isBefore(date);
  }
}
