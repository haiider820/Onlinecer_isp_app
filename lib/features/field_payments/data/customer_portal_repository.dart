import '../../../core/network/api_exceptions.dart';
import '../../../core/storage/secure_storage.dart';
import '../../../models/field_payment.dart';
import 'customer_portal_network.dart';

/// The signed-in customer, as restored from storage. There is no customer
/// `/me` endpoint, so restore is token-presence based (a stored, unexpired
/// token): the portal screen's `GET /customer/portal` is the live proof,
/// and a 401 there clears the session via the customer [ApiClient].
class CustomerSession {
  const CustomerSession({
    this.customerId,
    this.customerName,
    this.customerNumber,
  });

  final String? customerId;
  final String? customerName;
  final String? customerNumber;
}

/// Handles customer sign-in through `POST /customer/login` and persists the
/// session under the `customer.*` keys only, so it can never overwrite the
/// employee (or scanner) session. Failures surface as typed [ApiException]s.
class CustomerPortalRepository {
  CustomerPortalRepository({required CustomerPortalNetwork network, required SecureStorage storage})
      : _network = network,
        _storage = storage;

  final CustomerPortalNetwork _network;
  final SecureStorage _storage;

  /// Authenticates the customer and persists the customer token + identity.
  /// A response with no token is a failed login (never navigate on it).
  Future<CustomerLoginResponse> login({
    required String email,
    required String password,
  }) async {
    final body = <String, Object?>{
      'email': email.trim(),
      'password': password,
    };

    final map = await _network.postCustomerLogin(body);
    final response = CustomerLoginResponse.fromJson(map);
    if (!response.hasToken) {
      throw const ServerFromException();
    }

    await _storage.saveCustomerSession(
      token: response.token!,
      tokenType: response.tokenType ?? 'Bearer',
      expiresAt: response.expiresAt,
      customerId: response.customerId,
      customerName: response.customerName,
      customerNumber: response.customerNumber,
    );

    // Readiness gate (mirror of the employee/scanner logins): the login
    // only succeeds once the token is confirmed readable from storage.
    await _storage.verifyCustomerSessionPersistence();
    return response;
  }

  /// Silent restore for the customer login screen: no stored token (or an
  /// expired one) → null (show the form). There is no customer `/me` to
  /// verify against — the stored identity is returned as-is, and the
  /// portal fetch proves the token live.
  Future<CustomerSession?> restoreSession() async {
    final token = await _storage.getCustomerToken();
    if (token == null || token.isEmpty) return null;
    if (await _storage.hasExpiredCustomerToken()) {
      await _storage.clearCustomerSession();
      return null;
    }
    return CustomerSession(
      customerId: await _storage.getCustomerId(),
      customerName: await _storage.getCustomerName(),
      customerNumber: await _storage.getCustomerNumber(),
    );
  }

  /// Fetches the portal (latest invoice, latest payment, recent payments).
  Future<CustomerPortal> fetchPortal() async {
    final map = await _network.getPortal();
    return CustomerPortal.fromJson(map);
  }

  /// Signs the customer out. There is NO customer logout endpoint in the
  /// spec, so this drops the token locally only (no server call) — the
  /// employee/scanner logout pattern of POST /logout does not apply here.
  /// The employee and scanner sessions are untouched.
  Future<void> logout() async {
    await _storage.clearCustomerSession();
  }
}
