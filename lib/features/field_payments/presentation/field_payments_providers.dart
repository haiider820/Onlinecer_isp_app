import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exceptions.dart';
import '../../../models/field_payment.dart';
import '../../auth/presentation/providers.dart';
import '../data/field_payments_network.dart';
import '../data/field_payments_repository.dart';

/// Collector flow providers (D26): home, customer search, invoices,
/// collection requests, the permission gate, and the collect controller.
///
/// The network seam mirrors every other feature: the repository takes a
/// [FieldPaymentsNetwork]; tests override [fieldPaymentsRepositoryProvider]
/// (or the network) instead of touching Dio.

/// Real HTTP-backed collector network (employee [ApiClient]).
final fieldPaymentsNetworkProvider = Provider<FieldPaymentsNetwork>((ref) {
  return DioFieldPaymentsNetwork(ref.watch(apiClientProvider));
});

/// Collector repository wiring the network layer.
final fieldPaymentsRepositoryProvider = Provider<FieldPaymentsRepository>((ref) {
  return FieldPaymentsRepository(network: ref.watch(fieldPaymentsNetworkProvider));
});

/// `GET /field-payments/home`: custody total + recent collection requests.
final fieldPaymentsHomeProvider = FutureProvider.autoDispose<FieldPaymentsHome>((ref) {
  return ref.watch(fieldPaymentsRepositoryProvider).fetchHome();
});

/// `GET /field-payments/customers/search?q=...`, keyed by the trimmed query.
/// The screen only reads this after the user taps Search — never on every
/// keystroke.
final fieldPaymentSearchProvider =
    FutureProvider.family.autoDispose<CustomerSearchResult, String>((ref, query) {
  return ref.watch(fieldPaymentsRepositoryProvider).searchCustomers(query);
});

/// `GET /field-payments/customers/{id}/invoices`, keyed by customer id.
final fieldPaymentCustomerInvoicesProvider =
    FutureProvider.family.autoDispose<List<PayableInvoice>, String>((ref, customerId) {
  return ref.watch(fieldPaymentsRepositoryProvider).fetchCustomerInvoices(customerId);
});

/// `GET /field-payments/requests`, keyed by 1-based page (20 rows/page).
final collectionRequestsProvider =
    FutureProvider.family.autoDispose<CollectionRequestsPage, int>((ref, page) {
  return ref.watch(fieldPaymentsRepositoryProvider).fetchRequests(page: page);
});

/// Dashboard tile gate (D26): the Field Payments tile is visible ONLY when
/// the stored login permissions contain `field_payment.collect`. The list
/// is persisted at login and refreshed from `GET /me` (AuthRepository), so
/// a restored session without a fresh login still gates correctly. A
/// missing list (legacy session) reads as "unknown" → hidden: never show a
/// dead tile to an unauthorized user.
final canCollectFieldPaymentsProvider = FutureProvider.autoDispose<bool>((ref) async {
  final permissions = await ref.watch(secureStorageProvider).getPermissions();
  return permissions?.contains('field_payment.collect') ?? false;
});

/// Dashboard tile count (D26): the custody total in whole rupees
/// (`custody_minor` / 100), labelled "Rs in custody" on the tile. The tile
/// reads this — not the home provider directly — so a failed home fetch
/// surfaces as the tile's error state (renders 0) without touching the
/// home screen's own provider.
final fieldPaymentsCustodyProvider = FutureProvider.autoDispose<int>((ref) async {
  final home = await ref.watch(fieldPaymentsHomeProvider.future);
  return home.custodyRupees;
});

/// What a successful collect returns to the UI. The copy is deliberately
/// PENDING, never "paid": the receipt number is only generated at Accounts
/// approval.
class CollectSuccess {
  const CollectSuccess({
    required this.customerName,
    required this.invoiceNumber,
    required this.amountPkr,
    required this.method,
    this.serverMessage,
  });

  final String customerName;
  final String invoiceNumber;
  final double amountPkr;
  final String method;
  final String? serverMessage;
}

/// Immutable collect-form state (mirrors ScannerAuthState).
class CollectState {
  const CollectState({this.isSubmitting = false, this.errorMessage, this.success});

  const CollectState.initial() : this();

  final bool isSubmitting;
  final String? errorMessage;

  /// Set on a successful submit; the screen swaps to the pending-state
  /// success view instead of navigating away.
  final CollectSuccess? success;

  bool get hasError => errorMessage != null;

  CollectState copyWith({
    bool? isSubmitting,
    String? errorMessage,
    bool clearError = false,
    CollectSuccess? success,
    bool clearSuccess = false,
  }) {
    return CollectState(
      isSubmitting: isSubmitting ?? this.isSubmitting,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      success: clearSuccess ? null : (success ?? this.success),
    );
  }
}

/// Drives the collect form: client-side validation first (never a network
/// call for a bad amount), then `POST /field-payments/collect`, then
/// refresh of the home + requests + tile providers so the new pending
/// request appears with no manual refresh (D24 pattern).
class CollectController extends Notifier<CollectState> {
  @override
  CollectState build() => const CollectState.initial();

  /// Submits a collection. Returns true only when the server accepted it.
  /// A second call while one is in flight returns false without firing a
  /// second POST (D23 double-submit guard).
  Future<bool> submit({
    required FieldPaymentCustomer customer,
    required PayableInvoice? invoice,
    required double? amountPkr,
    required String? method,
    String? notes,
  }) async {
    if (state.isSubmitting) return false;

    final validationError = CollectValidation.validate(
      invoice: invoice,
      amountPkr: amountPkr,
      method: method,
    );
    if (validationError != null) {
      state = state.copyWith(errorMessage: validationError);
      return false;
    }

    state = state.copyWith(isSubmitting: true, clearError: true);
    try {
      final result = await ref.read(fieldPaymentsRepositoryProvider).collect(
            customerId: customer.id,
            invoiceId: invoice!.id,
            amountPkr: amountPkr!,
            method: method!,
            notes: notes,
          );
      ref.invalidate(fieldPaymentsHomeProvider);
      ref.invalidate(collectionRequestsProvider);
      ref.invalidate(fieldPaymentsCustodyProvider);
      state = state.copyWith(
        isSubmitting: false,
        success: CollectSuccess(
          customerName: customer.name ?? customer.customerNumber ?? customer.id,
          invoiceNumber: invoice.invoiceNumber ?? invoice.id,
          amountPkr: amountPkr,
          method: method,
          serverMessage: result.message,
        ),
      );
      return true;
    } catch (e) {
      final message =
          e is ApiException ? e.message : 'Something went wrong. Please try again.';
      state = state.copyWith(isSubmitting: false, errorMessage: message);
      return false;
    }
  }

  /// Clears the success view (e.g. "Collect another") back to the form.
  void reset() {
    state = const CollectState.initial();
  }
}

final collectControllerProvider =
    NotifierProvider<CollectController, CollectState>(CollectController.new);
