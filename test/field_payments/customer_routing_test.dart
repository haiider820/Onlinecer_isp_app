import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:isp_onlinecer/core/router/app_router.dart';
import 'package:isp_onlinecer/core/storage/secure_storage.dart';
import 'package:isp_onlinecer/core/theme/app_theme.dart';
import 'package:isp_onlinecer/features/auth/presentation/providers.dart';
import 'package:isp_onlinecer/features/field_payments/data/customer_portal_network.dart';
import 'package:isp_onlinecer/features/field_payments/data/customer_portal_repository.dart';
import 'package:isp_onlinecer/features/field_payments/presentation/customer_portal_providers.dart';
import 'package:isp_onlinecer/models/field_payment.dart';

/// D26 customer routing: a customer session goes to the portal and never to
/// the employee dashboard; an employee session is unaffected; customer login
/// never overwrites the employee token.
///
/// Real [buildAppRouter] + in-memory storage; only the portal provider is
/// faked — never a live server. Sessions are seeded AFTER boot settles (the
/// scanner-redirect-test pattern), so the boot gate itself never fires a
/// real `GET /me`. Bounded pumps only: the login screens run repeating
/// animations, so `pumpAndSettle` can never settle.

class _InMemoryFlutterSecureStorage extends FlutterSecureStorage {
  final Map<String, String> _store = {};

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      _store.remove(key);
    } else {
      _store[key] = value;
    }
  }

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => _store[key];

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => _store.remove(key);

  @override
  Future<void> deleteAll({
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => _store.clear();
}

class _FakeCustomerPortalNetwork implements CustomerPortalNetwork {
  Map<String, dynamic> loginResponse = const {
    'message': 'Login successful.',
    'token_type': 'Bearer',
    'token': 'customer-token-abc',
    'expires_at': '2099-12-27T10:00:00.000000Z',
    'user': {'id': 42, 'name': 'Bilal Mehmood'},
    'customer': {'id': 'cust-1', 'customer_number': '2026-0012'},
  };

  @override
  Future<Map<String, dynamic>> postCustomerLogin(Map<String, Object?> body) async =>
      loginResponse;

  @override
  Future<Map<String, dynamic>> getPortal() async => const {
        'latest_invoice': null,
        'latest_payment': null,
        'recent_payments': [],
      };
}

const _portalFixture = CustomerPortal();

Future<bool> _pumpUntil(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) return true;
  }
  return false;
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  late _InMemoryFlutterSecureStorage backing;
  late SecureStorage storage;

  setUp(() {
    backing = _InMemoryFlutterSecureStorage();
    storage = SecureStorage(backing);
  });

  Future<void> seedEmployeeSession() => storage.saveSession(
        token: 'employee_token_here',
        tokenType: 'Bearer',
        expiresAt: '2099-10-10T11:00:00.000000Z',
        employeeId: 'employee_uuid',
        employeeName: 'Ahmed Raza',
        employeeEmail: 'a@b.pk',
        functionalTeamType: 'survey',
        teamName: 'Survey Team',
      );

  Future<void> seedCustomerSession() => storage.saveCustomerSession(
        token: 'customer_token_here',
        tokenType: 'Bearer',
        expiresAt: '2099-12-27T10:00:00.000000Z',
        customerId: 'cust-1',
        customerName: 'Bilal Mehmood',
        customerNumber: '2026-0012',
      );

  /// Pumps the real router; the boot gate settles on the staff login when
  /// no session exists. The portal provider is overridden with an empty
  /// fixture — the session provider stays real (it is storage-only: the
  /// customer restore never touches the network).
  Future<GoRouter> pumpApp(WidgetTester tester) async {
    final router = buildAppRouter(storage: storage);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          secureStorageProvider.overrideWithValue(storage),
          customerPortalProvider.overrideWith((ref) async => _portalFixture),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: ThemeMode.light,
        ),
      ),
    );
    expect(
      await _pumpUntil(tester, find.text('Log in to ISP 360')),
      isTrue,
      reason: 'boot must settle on the staff login',
    );
    return router;
  }

  testWidgets('(a) no session: customer portal redirects to staff login', (tester) async {
    final router = await pumpApp(tester);
    router.go(Routes.customerPortal);

    expect(await _pumpUntil(tester, find.text('Log in to ISP 360')), isTrue);
  });

  testWidgets('(b) customer session: portal renders, never the dashboard', (tester) async {
    final router = await pumpApp(tester);
    await seedCustomerSession();
    router.go(Routes.customerPortal);

    expect(await _pumpUntil(tester, find.text('Customer Portal')), isTrue);
    expect(find.text('No invoice yet.'), findsOneWidget);
    expect(find.text('No payment yet.'), findsOneWidget);
    expect(find.text('Bilal Mehmood  •  2026-0012'), findsOneWidget);
  });

  testWidgets('(c) employee session: portal redirects to customer login', (tester) async {
    final router = await pumpApp(tester);
    await seedEmployeeSession();
    router.go(Routes.customerPortal);

    expect(await _pumpUntil(tester, find.text('Customer login')), isTrue);
  });

  testWidgets('(d) customer-only session: dashboard redirects to the portal', (
    tester,
  ) async {
    final router = await pumpApp(tester);
    await seedCustomerSession();
    router.go(Routes.dashboard);

    expect(await _pumpUntil(tester, find.text('Customer Portal')), isTrue);
  });

  testWidgets('(e) customer login screen is reachable with an employee session', (
    tester,
  ) async {
    final router = await pumpApp(tester);
    await seedEmployeeSession();
    router.go(Routes.customerLogin);

    expect(await _pumpUntil(tester, find.text('Customer login')), isTrue);
  });

  testWidgets('(f) staff login link reaches the customer form', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Customer login? Sign in here'));

    expect(await _pumpUntil(tester, find.text('Customer login')), isTrue);
  });

  group('CustomerPortalRepository.login', () {
    late _FakeCustomerPortalNetwork network;
    late CustomerPortalRepository repository;

    setUp(() {
      network = _FakeCustomerPortalNetwork();
      repository = CustomerPortalRepository(network: network, storage: storage);
    });

    test('customer login never overwrites the employee token', () async {
      await seedEmployeeSession();
      final employeeTokenBefore = await storage.getToken();

      final response = await repository.login(
        email: '2026-0012@malik-it-services.portal.local',
        password: 'customer-password',
      );

      expect(response.hasToken, isTrue);
      expect(await storage.getCustomerToken(), 'customer-token-abc');
      expect(await storage.getCustomerName(), 'Bilal Mehmood');
      expect(await storage.getCustomerNumber(), '2026-0012');
      // The employee session is byte-for-byte untouched.
      expect(await storage.getToken(), employeeTokenBefore);
      expect(await storage.isLoggedIn(), isTrue);
      expect(await storage.isCustomerLoggedIn(), isTrue);
    });

    test('customer login with no employee session leaves it absent', () async {
      await repository.login(
        email: '2026-0012@malik-it-services.portal.local',
        password: 'customer-password',
      );
      expect(await storage.getToken(), isNull);
      expect(await storage.getCustomerToken(), 'customer-token-abc');
    });

    test('a response with no token throws instead of saving', () async {
      network.loginResponse = const {'message': 'Login failed.'};
      expect(
        () => repository.login(email: 'a@b.pk', password: 'wrong'),
        throwsA(isA<Exception>()),
      );
      expect(await storage.getCustomerToken(), isNull);
    });

    test('customer logout clears only the customer keys', () async {
      await seedEmployeeSession();
      await seedCustomerSession();
      await repository.logout();
      expect(await storage.getCustomerToken(), isNull);
      expect(await storage.getToken(), isNotNull);
      expect(await storage.isLoggedIn(), isTrue);
      expect(await storage.isCustomerLoggedIn(), isFalse);
    });
  });
}
