import '../../../core/constants/app_constants.dart';
import '../../../core/network/api_client.dart';

/// Minimal seam over the HTTP layer that [FieldPaymentsRepository] depends
/// on, so the collector flow is unit-testable without a real server or dio
/// instance. Mirrors AuthNetwork / ScannerNetwork: the interface is the
/// seam, the Dio class is the real implementation (employee [ApiClient] —
/// the collector endpoints require the employee token + the
/// `field_payment.collect` permission).
abstract interface class FieldPaymentsNetwork {
  Future<Map<String, dynamic>> getHome();
  Future<Map<String, dynamic>> searchCustomers(String query);
  Future<Map<String, dynamic>> getCustomerInvoices(String customerId);
  Future<Map<String, dynamic>> collect(Map<String, Object?> body);
  Future<Map<String, dynamic>> getRequests({required int page, required int perPage});
}

/// Real [FieldPaymentsNetwork] backed by the employee [ApiClient].
class DioFieldPaymentsNetwork implements FieldPaymentsNetwork {
  DioFieldPaymentsNetwork(this._client);

  final ApiClient _client;

  @override
  Future<Map<String, dynamic>> getHome() {
    return _client.getMap(Endpoints.fieldPaymentsHome);
  }

  @override
  Future<Map<String, dynamic>> searchCustomers(String query) {
    return _client.getMap(
      Endpoints.fieldPaymentsSearch,
      query: {'q': query},
    );
  }

  @override
  Future<Map<String, dynamic>> getCustomerInvoices(String customerId) {
    return _client.getMap(Endpoints.fieldPaymentCustomerInvoices(customerId));
  }

  @override
  Future<Map<String, dynamic>> collect(Map<String, Object?> body) {
    return _client.postMap(Endpoints.fieldPaymentsCollect, data: body);
  }

  @override
  Future<Map<String, dynamic>> getRequests({required int page, required int perPage}) {
    return _client.getMap(
      Endpoints.fieldPaymentsRequests,
      query: {'page': page, 'per_page': perPage},
    );
  }
}
