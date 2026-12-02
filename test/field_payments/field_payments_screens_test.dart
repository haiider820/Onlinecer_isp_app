import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:isp_onlinecer/features/field_payments/data/customer_portal_repository.dart';
import 'package:isp_onlinecer/features/field_payments/presentation/collection_requests_screen.dart';
import 'package:isp_onlinecer/features/field_payments/presentation/customer_portal_providers.dart';
import 'package:isp_onlinecer/features/field_payments/presentation/customer_portal_screen.dart';
import 'package:isp_onlinecer/features/field_payments/presentation/customer_search_screen.dart';
import 'package:isp_onlinecer/features/field_payments/presentation/field_payments_home_screen.dart';
import 'package:isp_onlinecer/features/field_payments/presentation/field_payments_providers.dart';
import 'package:isp_onlinecer/models/field_payment.dart';

/// D26 screen tests: home / search / requests / portal render the real
/// live shapes (fixtures from the 2026-12-02 live check). Provider
/// overrides only — no network, no router (navigation targets are covered
/// by the routing + gate tests).

const _home = FieldPaymentsHome(
  custodyMinor: 352500,
  custodyDisplay: 'PKR 3,525.00',
  currency: 'PKR',
  recentRequests: [
    CollectionRequest(
      id: 'fce8a601-877a-4ccd-8f2a-abd3ffbf7a04',
      customerName: 'Bilal Mehmood',
      customerNumber: '2026-0012',
      invoiceNumber: 'INV-00012',
      amountMinor: 352500,
      amountDisplay: '3,525.00',
      method: 'CASH',
      status: 'APPROVED',
      receiptNumber: 'REC-LIFVW0ESTH',
      custodyStatus: 'HELD_BY_EMPLOYEE',
    ),
    CollectionRequest(
      id: 'pending-1',
      customerName: 'Ayesha Khan',
      customerNumber: '2026-0013',
      invoiceNumber: 'INV-000031',
      amountMinor: 150000,
      method: 'EASYPAISA',
      status: 'PENDING',
    ),
  ],
);

const _searchResult = CustomerSearchResult(
  customer: FieldPaymentCustomer(
    id: 'ed177d5a-d96f-469b-9144-42e04da2987d',
    name: 'Bilal Mehmood',
    customerNumber: '2026-0012',
    phone: '0321-7945638',
    address: 'House 45, Street 21, F-10/1, Islamabad',
    area: 'F-10',
    status: 'ACTIVE',
  ),
  invoices: [
    PayableInvoice(
      id: 'e4915ef7-5e59-4364-8bf5-f146cde9bb85',
      invoiceNumber: 'INV-000018',
      status: 'UNPAID',
      dueDate: '2026-10-08',
      totalMinor: 350000,
      balanceMinor: 350000,
      amountDisplay: '3,500.00',
    ),
    PayableInvoice(
      id: 'paid-1',
      invoiceNumber: 'INV-000011',
      status: 'PAID',
      totalMinor: 350000,
      balanceMinor: 0,
    ),
  ],
);

const _requestsPage = CollectionRequestsPage(
  requests: [
    CollectionRequest(
      id: 'fce8a601-877a-4ccd-8f2a-abd3ffbf7a04',
      customerName: 'Bilal Mehmood',
      customerNumber: '2026-0012',
      invoiceNumber: 'INV-00012',
      amountMinor: 352500,
      amountDisplay: '3,525.00',
      method: 'CASH',
      status: 'APPROVED',
      receiptNumber: 'REC-LIFVW0ESTH',
    ),
    CollectionRequest(
      id: 'rej-1',
      customerName: 'Ayesha Khan',
      customerNumber: '2026-0013',
      invoiceNumber: 'INV-000031',
      amountMinor: 150000,
      method: 'JAZZCASH',
      status: 'REJECTED',
      rejectionReason: 'Wrong amount entered.',
    ),
  ],
  total: 2,
);

const _portal = CustomerPortal(
  latestInvoice: PayableInvoice(
    id: 'inv-latest',
    invoiceNumber: 'INV-000029',
    status: 'UNPAID',
    dueDate: '2026-12-08',
    totalMinor: 350000,
    balanceMinor: 350000,
    amountDisplay: '3,500.00',
  ),
  latestPayment: CustomerPayment(
    receiptNumber: 'REC-LIFVW0ESTH',
    reference: 'COL-2026-0001',
    amountMinor: 352500,
    method: 'CASH',
    status: 'APPROVED',
    receivedAt: '2026-09-16T04:10:00.000000Z',
    invoices: [
      CustomerAllocatedInvoice(invoiceNumber: 'INV-00012', amountMinor: 352500),
    ],
  ),
  recentPayments: [
    CustomerPayment(
      receiptNumber: 'REC-LIFVW0ESTH',
      reference: 'COL-2026-0001',
      amountMinor: 352500,
      method: 'CASH',
      status: 'APPROVED',
      receivedAt: '2026-09-16T04:10:00.000000Z',
      invoices: [
        CustomerAllocatedInvoice(invoiceNumber: 'INV-00012', amountMinor: 352500),
      ],
    ),
  ],
);

Future<void> _pump(
  WidgetTester tester,
  Widget screen, {
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(home: screen),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  group('FieldPaymentsHomeScreen', () {
    testWidgets('custody hero + recent requests + pending has no receipt', (tester) async {
      await _pump(
        tester,
        const FieldPaymentsHomeScreen(),
        overrides: [
          fieldPaymentsHomeProvider.overrideWith((ref) async => _home),
        ],
      );

      expect(find.text('Field Payments'), findsOneWidget);
      expect(find.text('PKR 3,525.00'), findsOneWidget);
      expect(find.text('Bilal Mehmood'), findsOneWidget);
      expect(find.text('Ayesha Khan'), findsOneWidget);
      // The approved request shows its receipt; the pending one must not
      // show a receipt number (there is none yet).
      expect(find.text('Receipt REC-LIFVW0ESTH'), findsOneWidget);
      expect(find.text('Approved'), findsOneWidget);
      expect(find.text('Pending'), findsOneWidget);
      expect(find.text('Collect a payment'), findsOneWidget);
    });
  });

  group('CustomerSearchScreen', () {
    testWidgets('search shows the customer + payable invoices only', (tester) async {
      await _pump(
        tester,
        const CustomerSearchScreen(),
        overrides: [
          fieldPaymentSearchProvider('2026-0012').overrideWith(
            (ref) async => _searchResult,
          ),
        ],
      );

      await tester.enterText(
        find.byType(TextField).first,
        '2026-0012',
      );
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();

      expect(find.text('Bilal Mehmood'), findsOneWidget);
      expect(find.text('2026-0012'), findsWidgets);
      expect(find.text('INV-000018'), findsOneWidget);
      // The PAID invoice is parsed but never offered for collection.
      expect(find.text('INV-000011'), findsNothing);
      expect(find.text('Balance 3,500.00  •  Due 2026-10-08'), findsOneWidget);
    });

    testWidgets('no match shows the honest empty message', (tester) async {
      await _pump(
        tester,
        const CustomerSearchScreen(),
        overrides: [
          fieldPaymentSearchProvider('03070000001').overrideWith(
            (ref) async => const CustomerSearchResult(
              message: 'No customer was found.',
            ),
          ),
        ],
      );

      await tester.enterText(
        find.byType(TextField).first,
        '03070000001',
      );
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();

      expect(find.text('No customer was found. Check the number and try again.'),
          findsOneWidget);
    });
  });

  group('CollectionRequestsScreen', () {
    testWidgets('status chips + receipt only when present + rejection reason', (
      tester,
    ) async {
      await _pump(
        tester,
        const CollectionRequestsScreen(),
        overrides: [
          collectionRequestsProvider(1).overrideWith((ref) async => _requestsPage),
        ],
      );

      expect(find.text('Collection Requests'), findsOneWidget);
      expect(find.text('Bilal Mehmood'), findsOneWidget);
      expect(find.text('Ayesha Khan'), findsOneWidget);
      expect(find.text('Receipt REC-LIFVW0ESTH'), findsOneWidget);
      expect(find.text('Rejected: Wrong amount entered.'), findsOneWidget);
      expect(find.text('Approved'), findsOneWidget);
      expect(find.text('Rejected'), findsOneWidget);
    });
  });

  group('CustomerPortalScreen', () {
    testWidgets('latest invoice + receipt + recent payments render', (tester) async {
      await _pump(
        tester,
        const CustomerPortalScreen(),
        overrides: [
          customerPortalProvider.overrideWith((ref) async => _portal),
          customerSessionProvider.overrideWith(
            (ref) async => const CustomerSession(
              customerId: 'cust-1',
              customerName: 'Bilal Mehmood',
              customerNumber: '2026-0012',
            ),
          ),
        ],
      );

      expect(find.text('Customer Portal'), findsOneWidget);
      expect(find.text('Bilal Mehmood  •  2026-0012'), findsOneWidget);
      expect(find.text('INV-000029'), findsOneWidget);
      // The receipt number is the latest-payment hero text.
      expect(find.text('REC-LIFVW0ESTH'), findsNWidgets(2));
      expect(find.text('COL-2026-0001'), findsOneWidget);
      expect(find.text('16 Sep 2026'), findsOneWidget);
      expect(find.text('Applied to: INV-00012'), findsOneWidget);
    });
  });
}
