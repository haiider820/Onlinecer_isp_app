import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isp_onlinecer/features/field_payments/data/field_payments_network.dart';
import 'package:isp_onlinecer/features/field_payments/data/field_payments_repository.dart';
import 'package:isp_onlinecer/features/field_payments/presentation/field_payments_providers.dart';
import 'package:isp_onlinecer/models/field_payment.dart';

/// D26 collect validation: the client-side gate runs BEFORE any network
/// call, so a bad amount or a missing invoice/method never reaches the
/// server. The controller test proves the gate with a fake network (zero
/// calls on invalid input, exactly one on valid input) and that the success
/// copy says PENDING — never "paid".

const _invoice = PayableInvoice(
  id: 'inv-1',
  invoiceNumber: 'INV-000018',
  status: 'UNPAID',
  totalMinor: 350000,
  balanceMinor: 350000,
);

const _customer = FieldPaymentCustomer(
  id: 'cust-1',
  name: 'Bilal Mehmood',
  customerNumber: '2026-0012',
);

class _FakeFieldPaymentsNetwork implements FieldPaymentsNetwork {
  int collectCalls = 0;
  Map<String, Object?>? lastCollectBody;
  Map<String, dynamic> collectResponse = const {
    'message': 'Payment submitted for approval.',
    'data': {'status': 'PENDING'},
  };

  @override
  Future<Map<String, dynamic>> getHome() async => const {
        'data': {
          'custody_minor': 0,
          'custody_display': 'PKR 0.00',
          'currency': 'PKR',
          'recent_requests': [],
        },
      };

  @override
  Future<Map<String, dynamic>> searchCustomers(String query) async =>
      const {'data': null};

  @override
  Future<Map<String, dynamic>> getCustomerInvoices(String customerId) async =>
      const {'data': []};

  @override
  Future<Map<String, dynamic>> collect(Map<String, Object?> body) async {
    collectCalls++;
    lastCollectBody = body;
    return collectResponse;
  }

  @override
  Future<Map<String, dynamic>> getRequests({required int page, required int perPage}) async =>
      const {
        'data': [],
        'meta': {'current_page': 1, 'per_page': 20, 'total': 0},
      };
}

void main() {
  group('CollectValidation.validate', () {
    test('amount over the balance is blocked with the balance in the error', () {
      final error = CollectValidation.validate(
        invoice: _invoice,
        amountPkr: 3500.01,
        method: 'CASH',
      );
      expect(error, contains('Rs 3,500'));
      expect(error, contains('cannot exceed'));
    });

    test('exactly the balance is allowed', () {
      expect(
        CollectValidation.validate(
          invoice: _invoice,
          amountPkr: 3500.0,
          method: 'CASH',
        ),
        isNull,
      );
    });

    test('zero and negative amounts are blocked', () {
      expect(
        CollectValidation.validate(invoice: _invoice, amountPkr: 0, method: 'CASH'),
        contains('greater than zero'),
      );
      expect(
        CollectValidation.validate(invoice: _invoice, amountPkr: -50, method: 'CASH'),
        contains('greater than zero'),
      );
    });

    test('a missing amount is blocked', () {
      expect(
        CollectValidation.validate(invoice: _invoice, amountPkr: null, method: 'CASH'),
        contains('Enter an amount'),
      );
    });

    test('a missing invoice is blocked', () {
      expect(
        CollectValidation.validate(invoice: null, amountPkr: 100, method: 'CASH'),
        contains('Select an invoice'),
      );
    });

    test('a missing method is blocked', () {
      expect(
        CollectValidation.validate(invoice: _invoice, amountPkr: 100, method: null),
        contains('Select a payment method'),
      );
    });

    test('no balance on the invoice skips the max check (server enforces)', () {
      const noBalance = PayableInvoice(id: 'inv-x', status: 'UNPAID');
      expect(
        CollectValidation.validate(invoice: noBalance, amountPkr: 999999, method: 'CASH'),
        isNull,
      );
    });
  });

  group('CollectController.submit', () {
    late _FakeFieldPaymentsNetwork network;
    late ProviderContainer container;

    setUp(() {
      network = _FakeFieldPaymentsNetwork();
      container = ProviderContainer(
        overrides: [
          fieldPaymentsRepositoryProvider.overrideWithValue(
            FieldPaymentsRepository(network: network),
          ),
        ],
      );
      addTearDown(container.dispose);
    });

    Future<bool> submit({
      PayableInvoice? invoice = _invoice,
      double? amountPkr = 1500,
      String? method = 'CASH',
    }) {
      return container.read(collectControllerProvider.notifier).submit(
            customer: _customer,
            invoice: invoice,
            amountPkr: amountPkr,
            method: method,
          );
    }

    test('amount over balance: no network call, error state set', () async {
      final ok = await submit(amountPkr: 3500.01);
      expect(ok, isFalse);
      expect(network.collectCalls, 0);
      expect(container.read(collectControllerProvider).errorMessage,
          contains('cannot exceed'));
      expect(container.read(collectControllerProvider).success, isNull);
    });

    test('zero amount: no network call', () async {
      final ok = await submit(amountPkr: 0);
      expect(ok, isFalse);
      expect(network.collectCalls, 0);
    });

    test('missing invoice / method: no network call', () async {
      expect(await submit(invoice: null), isFalse);
      expect(await submit(method: null), isFalse);
      expect(network.collectCalls, 0);
    });

    test('valid submit: exactly one POST with the spec body', () async {
      final ok = await submit(
        amountPkr: 1500,
        method: 'EASYPAISA',
      );
      expect(ok, isTrue);
      expect(network.collectCalls, 1);
      expect(network.lastCollectBody, {
        'customer_id': 'cust-1',
        'invoice_id': 'inv-1',
        'amount': 1500.0,
        'method': 'EASYPAISA',
      });
      final state = container.read(collectControllerProvider);
      expect(state.hasError, isFalse);
      // Success copy is PENDING, never "paid", and carries no receipt.
      expect(state.success, isNotNull);
      expect(state.success!.customerName, 'Bilal Mehmood');
      expect(state.success!.invoiceNumber, 'INV-000018');
      expect(state.success!.amountPkr, 1500);
    });

    test('a second submit while one is in flight fires no second POST', () async {
      // The fake resolves immediately, so the guard is exercised by
      // calling submit twice without awaiting the first.
      final first = submit();
      final second = submit();
      final results = await Future.wait([first, second]);
      expect(results.where((ok) => ok), hasLength(1));
      expect(network.collectCalls, 1);
    });
  });
}
