import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exceptions.dart';
import '../../../models/field_payment.dart';
import '../../auth/presentation/providers.dart' show secureStorageProvider;
import '../data/customer_portal_network.dart';
import '../data/customer_portal_repository.dart';

/// Customer-portal providers (D26): the customer ApiClient (reads
/// `customer.token`, never the employee token), the portal repository, the
/// customer login controller, the silent-restore session provider, and the
/// portal provider. Mirrors the scanner providers file.

/// The customer-session dio client: same base URL, interceptor reads
/// `customer.token` (never the employee token).
final customerApiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient.customer(storage: ref.watch(secureStorageProvider));
});

/// Real HTTP-backed customer-portal network.
final customerPortalNetworkProvider = Provider<CustomerPortalNetwork>((ref) {
  return DioCustomerPortalNetwork(ref.watch(customerApiClientProvider));
});

/// Customer-portal repository wiring the network + storage.
final customerPortalRepositoryProvider = Provider<CustomerPortalRepository>((ref) {
  return CustomerPortalRepository(
    network: ref.watch(customerPortalNetworkProvider),
    storage: ref.watch(secureStorageProvider),
  );
});

/// Immutable customer-login form state (mirrors AuthState).
class CustomerAuthState {
  const CustomerAuthState({this.isSubmitting = false, this.errorMessage});

  const CustomerAuthState.initial() : this();

  final bool isSubmitting;
  final String? errorMessage;

  bool get hasError => errorMessage != null;

  CustomerAuthState copyWith({bool? isSubmitting, String? errorMessage, bool clearError = false}) {
    return CustomerAuthState(
      isSubmitting: isSubmitting ?? this.isSubmitting,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Drives the customer login flow (mirrors ScannerAuthController).
class CustomerAuthController extends Notifier<CustomerAuthState> {
  @override
  CustomerAuthState build() => const CustomerAuthState.initial();

  /// Login currently in flight, if any — same double-tap guard as
  /// [AuthController]: a second call while one is running returns this same
  /// future instead of firing a second POST /customer/login.
  Future<CustomerLoginResponse?>? _loginInFlight;

  Future<CustomerLoginResponse?> login({
    required String email,
    required String password,
  }) {
    final inFlight = _loginInFlight;
    if (inFlight != null) return inFlight;
    final future = _performLogin(email: email, password: password);
    _loginInFlight = future;
    return future;
  }

  Future<CustomerLoginResponse?> _performLogin({
    required String email,
    required String password,
  }) async {
    state = state.copyWith(isSubmitting: true, clearError: true);
    try {
      final repo = ref.read(customerPortalRepositoryProvider);
      final response = await repo.login(email: email, password: password);
      state = state.copyWith(isSubmitting: false);
      return response;
    } catch (e) {
      final message = e is ApiException ? e.message : 'Something went wrong. Please try again.';
      state = state.copyWith(isSubmitting: false, errorMessage: message);
      return null;
    } finally {
      _loginInFlight = null;
    }
  }

  /// Signs the customer session out (customer keys only — the employee and
  /// scanner sessions are untouched) and resets the form state. The
  /// refresh-before-clear / invalidate-after dance is the D1 rule for the
  /// plain (non-autoDispose) session provider below: without it the
  /// provider keeps serving the pre-logout session until the app restarts.
  Future<bool> logout() async {
    try {
      // The refresh is wanted for its side effect only (a synchronous
      // rebuild while the token is still stored); its result is discarded.
      final _ = ref.refresh(customerSessionProvider);
      await ref.read(customerPortalRepositoryProvider).logout();
      ref.invalidate(customerSessionProvider);
      state = const CustomerAuthState.initial();
      return true;
    } catch (e) {
      final message = e is ApiException ? e.message : 'Something went wrong. Please try again.';
      state = state.copyWith(errorMessage: message);
      return false;
    }
  }
}

final customerAuthControllerProvider =
    NotifierProvider<CustomerAuthController, CustomerAuthState>(CustomerAuthController.new);

/// Silent restore of the customer session: a stored, unexpired token yields
/// the session; no token / expired token yields null (show the form).
/// There is no customer `/me` endpoint — the portal fetch is the live
/// proof, and a 401 there clears the session via the customer ApiClient.
final customerSessionProvider = FutureProvider<CustomerSession?>((ref) async {
  return ref.watch(customerPortalRepositoryProvider).restoreSession();
});

/// `GET /customer/portal`: latest invoice, latest payment, recent payments.
final customerPortalProvider = FutureProvider.autoDispose<CustomerPortal>((ref) {
  return ref.watch(customerPortalRepositoryProvider).fetchPortal();
});
