import '../../../core/constants/app_constants.dart';
import '../../../core/network/api_client.dart';

/// Minimal seam over the HTTP layer that [CustomerPortalRepository] depends
/// on. Mirrors ScannerNetwork: the interface is the seam, the Dio class is
/// the real implementation — but on the CUSTOMER [ApiClient] (reads
/// `customer.token`, never the employee token).
abstract interface class CustomerPortalNetwork {
  Future<Map<String, dynamic>> postCustomerLogin(Map<String, Object?> body);
  Future<Map<String, dynamic>> getPortal();
}

/// Real [CustomerPortalNetwork] backed by the customer [ApiClient].
class DioCustomerPortalNetwork implements CustomerPortalNetwork {
  DioCustomerPortalNetwork(this._client);

  final ApiClient _client;

  @override
  Future<Map<String, dynamic>> postCustomerLogin(Map<String, Object?> body) {
    return _client.postMap(Endpoints.customerLogin, data: body);
  }

  @override
  Future<Map<String, dynamic>> getPortal() {
    return _client.getMap(Endpoints.customerPortal);
  }
}
