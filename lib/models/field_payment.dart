import '../shared/formatting/format_minor_price.dart';

/// Mobile Customer Payment and Receipt API models (D26).
///
/// Hand-written lenient parsing (like [OltProfiles], no codegen): the
/// endpoint shapes below were verified live on 2026-12-02, but the
/// collect + customer-login responses were NOT seen live (a collect is a
/// write, and no customer credentials exist) — so every field is optional
/// and every wrong-typed value degrades to null instead of throwing.
/// Money is in minor units on the wire (`balance_minor`); display uses the
/// server's `*_display` string when present, otherwise
/// [formatMinorPrice] ("Rs X,XXX", the app convention, no decimals).

/// Payment methods accepted by `POST /field-payments/collect`.
abstract final class CollectPaymentMethod {
  CollectPaymentMethod._();

  static const String cash = 'CASH';
  static const String bankTransfer = 'BANK_TRANSFER';
  static const String card = 'CARD';
  static const String easypaisa = 'EASYPAISA';
  static const String jazzcash = 'JAZZCASH';
  static const String other = 'OTHER';

  static const List<String> all = <String>[
    cash,
    bankTransfer,
    card,
    easypaisa,
    jazzcash,
    other,
  ];

  static String labelFor(String method) => switch (method.toUpperCase()) {
        cash => 'Cash',
        bankTransfer => 'Bank transfer',
        card => 'Card',
        easypaisa => 'Easypaisa',
        jazzcash => 'JazzCash',
        other => 'Other',
        _ => method,
      };
}

/// One customer from `GET /field-payments/customers/search`.
class FieldPaymentCustomer {
  const FieldPaymentCustomer({
    required this.id,
    this.name,
    this.customerNumber,
    this.customerType,
    this.phone,
    this.email,
    this.nationalId,
    this.address,
    this.area,
    this.status,
  });

  final String id;
  final String? name;
  final String? customerNumber;
  final String? customerType;
  final String? phone;
  final String? email;
  final String? nationalId;
  final String? address;
  final String? area;
  final String? status;

  static FieldPaymentCustomer? fromJsonOrNull(Map<String, dynamic>? json) {
    if (json == null) return null;
    final id = _string(json['id']);
    if (id == null || id.isEmpty) return null;
    return FieldPaymentCustomer(
      id: id,
      name: _string(json['name']),
      customerNumber: _string(json['customer_number']),
      customerType: _string(json['customer_type']),
      phone: _string(json['phone']),
      email: _string(json['email']),
      nationalId: _string(json['national_id']),
      address: _string(json['address']),
      area: _string(json['area']),
      status: _string(json['status']),
    );
  }
}

/// One payable invoice: the search result, the per-customer list, and the
/// portal's latest invoice all share this shape.
class PayableInvoice {
  const PayableInvoice({
    required this.id,
    this.invoiceNumber,
    this.status,
    this.issueDate,
    this.dueDate,
    this.totalMinor,
    this.balanceMinor,
    this.amountDisplay,
  });

  final String id;
  final String? invoiceNumber;
  final String? status;
  final String? issueDate;
  final String? dueDate;
  final int? totalMinor;
  final int? balanceMinor;

  /// Server display string (e.g. "3,500.00") when the backend sends one.
  final String? amountDisplay;

  /// Only UNPAID / PARTIALLY_PAID / OVERDUE invoices can be collected
  /// against (spec §3). Anything else — PAID, VOID, unknown — is not
  /// offered in the collect form.
  bool get isPayable {
    switch (status?.toUpperCase()) {
      case 'UNPAID':
      case 'PARTIALLY_PAID':
      case 'OVERDUE':
        return true;
      default:
        return false;
    }
  }

  /// Display amount: the server string when present, otherwise the
  /// balance in minor units formatted as "Rs X,XXX".
  String get displayAmount {
    if (amountDisplay != null && amountDisplay!.isNotEmpty) {
      return amountDisplay!;
    }
    final balance = balanceMinor;
    if (balance == null) return '—';
    return formatMinorPrice(balance);
  }

  /// Display balance, same rule as [displayAmount].
  String get displayBalance => displayAmount;

  static PayableInvoice? fromJsonOrNull(Map<String, dynamic>? json) {
    if (json == null) return null;
    final id = _string(json['id']);
    if (id == null || id.isEmpty) return null;
    return PayableInvoice(
      id: id,
      invoiceNumber: _string(json['invoice_number']),
      status: _string(json['status']),
      issueDate: _string(json['issue_date']),
      dueDate: _string(json['due_date']),
      totalMinor: _integer(json['total_minor']),
      balanceMinor: _integer(json['balance_minor']),
      amountDisplay: _string(json['amount_display']),
    );
  }
}

/// One collection-request row: `GET /field-payments/home` recent requests
/// and `GET /field-payments/requests` share this shape (verified live).
class CollectionRequest {
  const CollectionRequest({
    required this.id,
    this.customerName,
    this.customerNumber,
    this.invoiceNumber,
    this.amountMinor,
    this.amountDisplay,
    this.method,
    this.status,
    this.receiptNumber,
    this.custodyStatus,
    this.rejectionReason,
    this.createdAt,
  });

  final String id;
  final String? customerName;
  final String? customerNumber;
  final String? invoiceNumber;
  final int? amountMinor;
  final String? amountDisplay;
  final String? method;
  final String? status;
  final String? receiptNumber;
  final String? custodyStatus;
  final String? rejectionReason;
  final String? createdAt;

  String get displayAmount {
    if (amountDisplay != null && amountDisplay!.isNotEmpty) {
      return amountDisplay!;
    }
    final amount = amountMinor;
    if (amount == null) return '—';
    return formatMinorPrice(amount);
  }

  static CollectionRequest? fromJsonOrNull(Map<String, dynamic>? json) {
    if (json == null) return null;
    final id = _string(json['id']);
    if (id == null || id.isEmpty) return null;
    return CollectionRequest(
      id: id,
      customerName: _string(json['customer_name']),
      customerNumber: _string(json['customer_number']),
      invoiceNumber: _string(json['invoice_number']),
      amountMinor: _integer(json['amount_minor']),
      amountDisplay: _string(json['amount_display']),
      method: _string(json['method']),
      status: _string(json['status']),
      receiptNumber: _string(json['receipt_number']),
      custodyStatus: _string(json['custody_status']),
      rejectionReason: _string(json['rejection_reason']),
      createdAt: _string(json['created_at']),
    );
  }
}

/// `GET /field-payments/home` (verified live): the collector's current
/// approved custody total + recent collection requests.
class FieldPaymentsHome {
  const FieldPaymentsHome({
    this.custodyMinor,
    this.custodyDisplay,
    this.currency,
    this.recentRequests = const [],
  });

  final int? custodyMinor;
  final String? custodyDisplay;
  final String? currency;
  final List<CollectionRequest> recentRequests;

  /// Custody in whole rupees (minor / 100) for the dashboard tile count.
  int get custodyRupees => (custodyMinor ?? 0) ~/ 100;

  /// Display custody: the server string when present ("PKR 3,525.00"),
  /// otherwise the minor amount formatted as "Rs X,XXX".
  String get displayCustody {
    if (custodyDisplay != null && custodyDisplay!.isNotEmpty) {
      return custodyDisplay!;
    }
    final custody = custodyMinor;
    if (custody == null) return '—';
    return formatMinorPrice(custody);
  }

  factory FieldPaymentsHome.fromJson(Map<String, dynamic> json) {
    final map = _dataOrSelf(json);
    return FieldPaymentsHome(
      custodyMinor: _integer(map['custody_minor']),
      custodyDisplay: _string(map['custody_display']),
      currency: _string(map['currency']),
      recentRequests: _list(map['recent_requests'])
          .map(CollectionRequest.fromJsonOrNull)
          .whereType<CollectionRequest>()
          .toList(growable: false),
    );
  }
}

/// `GET /field-payments/customers/search?q=...` (verified live): the
/// matching customer + their payable invoices, or `customer == null` when
/// nothing matched (the endpoint still returns 200 with
/// `message: "No customer was found."`).
class CustomerSearchResult {
  const CustomerSearchResult({this.customer, this.invoices = const [], this.message});

  final FieldPaymentCustomer? customer;
  final List<PayableInvoice> invoices;
  final String? message;

  /// Payable invoices only — the collect form never offers a PAID (or
  /// otherwise uncollectable) invoice.
  List<PayableInvoice> get payableInvoices =>
      invoices.where((invoice) => invoice.isPayable).toList(growable: false);

  factory CustomerSearchResult.fromJson(Map<String, dynamic> json) {
    final map = _dataOrSelf(json);
    // No match: `data: null` — the top-level `message` carries the reason.
    if (map.isEmpty) {
      return CustomerSearchResult(message: _string(json['message']));
    }
    return CustomerSearchResult(
      customer: FieldPaymentCustomer.fromJsonOrNull(_map(map['customer'])),
      invoices: _list(map['invoices'])
          .map(PayableInvoice.fromJsonOrNull)
          .whereType<PayableInvoice>()
          .toList(growable: false),
      message: _string(json['message']),
    );
  }
}

/// One page of `GET /field-payments/requests`.
class CollectionRequestsPage {
  const CollectionRequestsPage({this.requests = const [], this.total});

  final List<CollectionRequest> requests;
  final int? total;

  factory CollectionRequestsPage.fromJson(Map<String, dynamic> json) {
    final map = json;
    final data = map['data'];
    final rows = data is List ? data : const [];
    final meta = _map(map['meta']);
    return CollectionRequestsPage(
      requests: rows
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .map(CollectionRequest.fromJsonOrNull)
          .whereType<CollectionRequest>()
          .toList(growable: false),
      total: _integer(meta?['total']),
    );
  }
}

/// One invoice a portal payment was allocated to (shape per spec §"Customer
/// receipt view": the payment exposes "the invoices to which it was
/// allocated" — parsed leniently, both object and bare-string rows).
class CustomerAllocatedInvoice {
  const CustomerAllocatedInvoice({this.invoiceNumber, this.amountMinor});

  final String? invoiceNumber;
  final int? amountMinor;

  static CustomerAllocatedInvoice? fromJsonOrNull(Object? value) {
    if (value is String) {
      return CustomerAllocatedInvoice(invoiceNumber: value);
    }
    if (value is! Map) return null;
    final map = Map<String, dynamic>.from(value);
    return CustomerAllocatedInvoice(
      invoiceNumber:
          _string(map['invoice_number']) ?? _string(map['number']),
      amountMinor: _integer(map['amount_minor']),
    );
  }
}

/// One payment on the customer portal: receipt number, reference, amount,
/// method, status, received time, allocated invoices.
class CustomerPayment {
  const CustomerPayment({
    this.receiptNumber,
    this.reference,
    this.amountMinor,
    this.amountDisplay,
    this.method,
    this.status,
    this.receivedAt,
    this.invoices = const [],
  });

  final String? receiptNumber;
  final String? reference;
  final int? amountMinor;
  final String? amountDisplay;
  final String? method;
  final String? status;
  final String? receivedAt;
  final List<CustomerAllocatedInvoice> invoices;

  String get displayAmount {
    if (amountDisplay != null && amountDisplay!.isNotEmpty) {
      return amountDisplay!;
    }
    final amount = amountMinor;
    if (amount == null) return '—';
    return formatMinorPrice(amount);
  }

  static CustomerPayment? fromJsonOrNull(Map<String, dynamic>? json) {
    if (json == null) return null;
    return CustomerPayment(
      receiptNumber: _string(json['receipt_number']),
      reference: _string(json['reference']),
      amountMinor: _integer(json['amount_minor']),
      amountDisplay: _string(json['amount_display']),
      method: _string(json['method']),
      status: _string(json['status']),
      receivedAt: _string(json['received_at']),
      invoices: json['invoices'] is List
          ? (json['invoices'] as List)
              .map(CustomerAllocatedInvoice.fromJsonOrNull)
              .whereType<CustomerAllocatedInvoice>()
              .toList(growable: false)
          : const [],
    );
  }
}

/// `GET /customer/portal` (shape per spec — NOT seen live: no customer
/// credentials exist, so every field is optional and the parse never
/// throws).
class CustomerPortal {
  const CustomerPortal({
    this.latestInvoice,
    this.latestPayment,
    this.recentPayments = const [],
  });

  final PayableInvoice? latestInvoice;
  final CustomerPayment? latestPayment;
  final List<CustomerPayment> recentPayments;

  factory CustomerPortal.fromJson(Map<String, dynamic> json) {
    final map = _dataOrSelf(json);
    return CustomerPortal(
      latestInvoice: PayableInvoice.fromJsonOrNull(_map(map['latest_invoice'])),
      latestPayment: CustomerPayment.fromJsonOrNull(_map(map['latest_payment'])),
      recentPayments: _list(map['recent_payments'])
          .map(CustomerPayment.fromJsonOrNull)
          .whereType<CustomerPayment>()
          .toList(growable: false),
    );
  }
}

/// `POST /customer/login` response (shape NOT seen live — parsed like the
/// employee login: token at the top level, identity under `user` or
/// `customer` or `data`). A missing/empty token means the login did not
/// produce a session.
class CustomerLoginResponse {
  const CustomerLoginResponse({
    this.token,
    this.tokenType,
    this.expiresAt,
    this.customerId,
    this.customerName,
    this.customerNumber,
  });

  final String? token;
  final String? tokenType;
  final String? expiresAt;
  final String? customerId;
  final String? customerName;
  final String? customerNumber;

  bool get hasToken => token != null && token!.isNotEmpty;

  factory CustomerLoginResponse.fromJson(Map<String, dynamic> json) {
    final map = json;
    final data = _map(map['data']);
    final user = _map(map['user']) ?? _map(data?['user']);
    final customer = _map(map['customer']) ?? _map(data?['customer']);
    final id = _string(map['id']) ??
        _string(user?['id']) ??
        _string(customer?['id']) ??
        _string(data?['id']);
    return CustomerLoginResponse(
      token: _string(map['token']) ?? _string(data?['token']),
      tokenType: _string(map['token_type']) ?? _string(data?['token_type']),
      expiresAt: _string(map['expires_at']) ?? _string(data?['expires_at']),
      customerId: id,
      customerName: _string(user?['name']) ??
          _string(customer?['name']) ??
          _string(map['name']) ??
          _string(data?['name']),
      customerNumber: _string(customer?['customer_number']) ??
          _string(data?['customer_number']),
    );
  }
}

/// `POST /field-payments/collect` response (shape NOT seen live — it is a
/// write, never called from the VM. Parsed leniently: the message and any
/// collection-request row survive, everything else degrades to null).
/// The response means PENDING, never "paid": the receipt number is only
/// generated at Accounts approval.
class CollectPaymentResult {
  const CollectPaymentResult({
    this.message,
    this.status,
    this.receiptNumber,
    this.request,
  });

  final String? message;
  final String? status;
  final String? receiptNumber;
  final CollectionRequest? request;

  factory CollectPaymentResult.fromJson(Map<String, dynamic> json) {
    final map = _dataOrSelf(json);
    final requestMap = _map(map['collection_request']) ??
        _map(map['request']) ??
        (map['id'] != null ? map : null);
    return CollectPaymentResult(
      message: _string(json['message']) ?? _string(map['message']),
      status: _string(map['status']),
      receiptNumber: _string(map['receipt_number']) ??
          _string(requestMap?['receipt_number']),
      request: requestMap == null
          ? null
          : CollectionRequest.fromJsonOrNull(requestMap),
    );
  }
}

/// Client-side collect validation (D26): runs BEFORE any network call, so
/// a bad amount or a missing invoice/method never reaches the server.
/// Pure function — unit-tested without Riverpod. Returns the error to show,
/// or null when the submission may proceed.
abstract final class CollectValidation {
  CollectValidation._();

  static String? validate({
    required PayableInvoice? invoice,
    required double? amountPkr,
    required String? method,
  }) {
    if (invoice == null) return 'Select an invoice.';
    if (amountPkr == null) return 'Enter an amount.';
    if (amountPkr <= 0) return 'Enter an amount greater than zero.';
    final balance = invoice.balanceMinor;
    if (balance != null && (amountPkr * 100).round() > balance) {
      return 'Amount cannot exceed the invoice balance of '
          '${formatMinorPrice(balance)}.';
    }
    if (method == null || method.isEmpty) return 'Select a payment method.';
    return null;
  }
}

/// Unwraps a Laravel `data` envelope when the payload is nested, otherwise
/// returns the map itself. An explicit `data: null` (search no-match) yields
/// an empty map — the caller reads the top-level `message` instead.
Map<String, dynamic> _dataOrSelf(Map<String, dynamic> json) {
  final data = json['data'];
  if (data is Map) return Map<String, dynamic>.from(data);
  if (data == null && json.containsKey('data')) return const {};
  return json;
}

Map<String, dynamic>? _map(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : null;

List<Map<String, dynamic>> _list(Object? value) => value is List
    ? value.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList()
    : const [];

String? _string(Object? value) => value?.toString();

int? _integer(Object? value) =>
    value is num ? value.toInt() : int.tryParse('$value');
