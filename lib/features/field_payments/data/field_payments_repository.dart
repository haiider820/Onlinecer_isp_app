import '../../../models/field_payment.dart';
import 'field_payments_network.dart';

/// Collector API calls, parsed into the lenient [FieldPaymentsHome] /
/// [CustomerSearchResult] / [PayableInvoice] / [CollectionRequestsPage]
/// models. Failures surface as typed [ApiException]s from the network
/// layer — the repository never invents data and never swallows a server
/// error.
class FieldPaymentsRepository {
  FieldPaymentsRepository({required FieldPaymentsNetwork network}) : _network = network;

  final FieldPaymentsNetwork _network;

  Future<FieldPaymentsHome> fetchHome() async {
    final map = await _network.getHome();
    return FieldPaymentsHome.fromJson(map);
  }

  Future<CustomerSearchResult> searchCustomers(String query) async {
    final map = await _network.searchCustomers(query.trim());
    return CustomerSearchResult.fromJson(map);
  }

  Future<List<PayableInvoice>> fetchCustomerInvoices(String customerId) async {
    final map = await _network.getCustomerInvoices(customerId);
    // The endpoint returns `{data: [...]}`; a bare list degrades the same
    // way via the `data` unwrap in the page parser.
    final data = map['data'];
    final rows = data is List ? data : const [];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .map(PayableInvoice.fromJsonOrNull)
        .whereType<PayableInvoice>()
        .toList(growable: false);
  }

  /// Submits a collection. The server creates a PENDING collection request
  /// (status `PENDING_ACCOUNT_APPROVAL`) — the response is NOT "paid" and
  /// carries NO receipt number; the receipt is generated at Accounts
  /// approval. Callers must validate with [CollectValidation] first; the
  /// repository does not re-validate.
  Future<CollectPaymentResult> collect({
    required String customerId,
    required String invoiceId,
    required double amountPkr,
    required String method,
    String? notes,
  }) async {
    final body = <String, Object?>{
      'customer_id': customerId,
      'invoice_id': invoiceId,
      // The spec amount is major PKR (e.g. 1500.00 for a 350000-minor
      // balance); send the parsed decimal, not minor units.
      'amount': amountPkr,
      'method': method,
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
    };
    final map = await _network.collect(body);
    return CollectPaymentResult.fromJson(map);
  }

  Future<CollectionRequestsPage> fetchRequests({required int page, int perPage = 20}) async {
    final map = await _network.getRequests(page: page, perPage: perPage);
    return CollectionRequestsPage.fromJson(map);
  }
}
