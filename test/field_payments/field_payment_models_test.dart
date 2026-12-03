import 'package:flutter_test/flutter_test.dart';
import 'package:isp_onlinecer/models/field_payment.dart';

/// D26 model tests: every fixture below is the REAL live shape Luna
/// verified on 2026-12-02 (home / search / requests), except the collect
/// fixture, which follows the spec shape (never seen live: a collect is
/// a write).

const Map<String, Object?> _homeMap = {
  'data': {
    'custody_minor': 352500,
    'custody_display': 'PKR 3,525.00',
    'currency': 'PKR',
    'recent_requests': [
      {
        'id': 'fce8a601-877a-4ccd-8f2a-abd3ffbf7a04',
        'customer_name': 'Bilal Mehmood',
        'customer_number': '2026-0012',
        'invoice_number': 'INV-00012',
        'amount_minor': 352500,
        'amount_display': '3,525.00',
        'method': 'CASH',
        'status': 'APPROVED',
        'receipt_number': 'REC-LIFVW0ESTH',
        'custody_status': 'HELD_BY_EMPLOYEE',
        'rejection_reason': null,
        'created_at': '2026-09-16T03:59:23.000000Z',
      },
    ],
  },
};

const Map<String, Object?> _searchMap = {
  'data': {
    'customer': {
      'id': 'ed177d5a-d96f-469b-9144-42e04da2987d',
      'name': 'Bilal Mehmood',
      'customer_number': '2026-0012',
      'customer_type': 'home',
      'phone': '0321-7945638',
      'email': '2026-0012@malik-it-services.portal.local',
      'national_id': null,
      'address': 'House 45, Street 21, F-10/1, Islamabad',
      'area': 'F-10',
      'status': 'ACTIVE',
    },
    'invoices': [
      {
        'id': 'e4915ef7-5e59-4364-8bf5-f146cde9bb85',
        'invoice_number': 'INV-000018',
        'status': 'UNPAID',
        'issue_date': '2026-10-01',
        'due_date': '2026-10-08',
        'total_minor': 350000,
        'balance_minor': 350000,
        'amount_display': '3,500.00',
      },
      {
        'id': 'b47a478b-eef1-4c18-bdc4-abc2ec36e94e',
        'invoice_number': 'INV-000024',
        'status': 'UNPAID',
        'issue_date': '2026-11-01',
        'due_date': '2026-11-08',
        'total_minor': 350000,
        'balance_minor': 350000,
        'amount_display': '3,500.00',
      },
      {
        'id': '21d42424-3ac2-49ce-8c90-74e9ddf03fa0',
        'invoice_number': 'INV-000029',
        'status': 'UNPAID',
        'issue_date': '2026-12-01',
        'due_date': '2026-12-08',
        'total_minor': 350000,
        'balance_minor': 350000,
        'amount_display': '3,500.00',
      },
    ],
  },
};

const Map<String, Object?> _noMatchMap = {
  'message': 'No customer was found.',
  'data': null,
};

void main() {
  group('FieldPaymentsHome (live shape)', () {
    test('parses custody + recent requests', () {
      final home = FieldPaymentsHome.fromJson(_homeMap);
      expect(home.custodyMinor, 352500);
      expect(home.displayCustody, 'PKR 3,525.00');
      expect(home.custodyRupees, 3525);
      expect(home.recentRequests, hasLength(1));
      final request = home.recentRequests.single;
      expect(request.customerName, 'Bilal Mehmood');
      expect(request.invoiceNumber, 'INV-00012');
      expect(request.status, 'APPROVED');
      expect(request.receiptNumber, 'REC-LIFVW0ESTH');
      expect(request.displayAmount, '3,525.00');
    });

    test('falls back to Rs formatting without a display string', () {
      final home = FieldPaymentsHome.fromJson({
        'data': {'custody_minor': 200000, 'currency': 'PKR', 'recent_requests': []},
      });
      expect(home.displayCustody, 'Rs 2,000');
      expect(home.custodyRupees, 2000);
    });

    test('a missing envelope never throws', () {
      final home = FieldPaymentsHome.fromJson(const {});
      expect(home.custodyMinor, isNull);
      expect(home.displayCustody, '—');
      expect(home.recentRequests, isEmpty);
    });
  });

  group('CustomerSearchResult (live shape)', () {
    test('parses the customer + three unpaid invoices', () {
      final result = CustomerSearchResult.fromJson(_searchMap);
      final customer = result.customer!;
      expect(customer.id, 'ed177d5a-d96f-469b-9144-42e04da2987d');
      expect(customer.name, 'Bilal Mehmood');
      expect(customer.customerNumber, '2026-0012');
      expect(customer.phone, '0321-7945638');
      expect(customer.nationalId, isNull);
      expect(result.invoices, hasLength(3));
      expect(result.payableInvoices, hasLength(3));
      final first = result.invoices.first;
      expect(first.invoiceNumber, 'INV-000018');
      expect(first.balanceMinor, 350000);
      expect(first.isPayable, isTrue);
      expect(first.displayBalance, '3,500.00');
    });

    test('a PAID invoice is parsed but never payable', () {
      final result = CustomerSearchResult.fromJson({
        'data': {
          'customer': {'id': 'c-1', 'name': 'Paid Customer'},
          'invoices': [
            {
              'id': 'inv-paid',
              'invoice_number': 'INV-PAID',
              'status': 'PAID',
              'total_minor': 100000,
              'balance_minor': 0,
            },
            {
              'id': 'inv-due',
              'invoice_number': 'INV-DUE',
              'status': 'OVERDUE',
              'total_minor': 100000,
              'balance_minor': 100000,
            },
          ],
        },
      });
      expect(result.invoices, hasLength(2));
      expect(result.payableInvoices, hasLength(1));
      expect(result.payableInvoices.single.invoiceNumber, 'INV-DUE');
    });

    test('no match yields a null customer + the server message', () {
      final result = CustomerSearchResult.fromJson(_noMatchMap);
      expect(result.customer, isNull);
      expect(result.invoices, isEmpty);
      expect(result.message, 'No customer was found.');
    });
  });

  group('CollectionRequestsPage (live shape)', () {
    test('parses rows + meta total', () {
      final page = CollectionRequestsPage.fromJson({
        'data': (_homeMap['data'] as Map<String, Object?>)['recent_requests'],
        'meta': {'current_page': 1, 'per_page': 20, 'total': 1},
      });
      expect(page.requests, hasLength(1));
      expect(page.total, 1);
      expect(page.requests.single.custodyStatus, 'HELD_BY_EMPLOYEE');
      expect(page.requests.single.rejectionReason, isNull);
    });
  });

  group('CollectPaymentResult (spec shape)', () {
    test('a pending result carries no receipt number', () {
      final result = CollectPaymentResult.fromJson({
        'message': 'Payment submitted for approval.',
        'data': {'status': 'PENDING', 'receipt_number': null},
      });
      expect(result.message, 'Payment submitted for approval.');
      expect(result.status, 'PENDING');
      expect(result.receiptNumber, isNull);
    });
  });
}
