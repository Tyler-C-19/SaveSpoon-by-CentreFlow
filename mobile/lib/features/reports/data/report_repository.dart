import '../../../core/network/api_client.dart';
import '../domain/report_options.dart';

class ReportRepository {
  ReportRepository(this.api);

  final ApiClient api;

  // The full name of the customer on the vendor's own order. The vendor's
  // order pages show first names only; the Report Customer sheet names them in
  // full.
  Future<String?> customerName(String orderId) async {
    final data = await api.get('/api/reports/customer/$orderId');
    return data['name'] as String?;
  }

  // Sends a report and returns the server's thank-you message. A listing,
  // photo or stall is named by its listing (or the customer's order); a
  // customer is named by the vendor's order. Throws ApiException, with
  // ReportCodes for a repeat (409) or the daily limit (429).
  Future<String> send({
    required ReportType type,
    required ReportReason reason,
    String? listingId,
    String? orderId,
    String details = '',
  }) async {
    final text = details.trim();
    final data = await api.post(
      '/api/reports',
      body: {
        'type': type.apiName,
        'reason': reason.code,
        'listingId': ?listingId,
        'orderId': ?orderId,
        if (text.isNotEmpty) 'details': text,
      },
    );
    return data['message'] as String? ?? type.sentMessage;
  }
}
