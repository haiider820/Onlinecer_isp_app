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
import 'package:isp_onlinecer/features/dashboard/presentation/dashboard_tiles_providers.dart';
import 'package:isp_onlinecer/features/field_payments/presentation/field_payments_providers.dart';
import 'package:isp_onlinecer/features/notifications/presentation/notification_providers.dart';
import 'package:isp_onlinecer/features/survey/presentation/dashboard_providers.dart';
import 'package:isp_onlinecer/models/auth.dart';
import 'package:isp_onlinecer/models/connection_request.dart';
import 'package:isp_onlinecer/models/dashboard.dart';
import 'package:isp_onlinecer/models/team.dart';
import 'package:isp_onlinecer/shared/widgets/team_dashboard_screen.dart';

/// D26 permission gate: the Field Payments tile is visible ONLY when the
/// session permissions contain `field_payment.collect`. An unauthorized
/// user never sees a dead tile — and the tile's providers are never read
/// when the gate is off, so no `GET /field-payments/home` fires for a user
/// who may not call it.
///
/// The harness mirrors `test/dashboard/dashboard_tiles_test.dart` (same
/// in-memory storage, same overrides) plus the two D26 overrides.

class _InMemoryFlutterSecureStorage extends FlutterSecureStorage {
  final Map<String, String> store = {};

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => store[key];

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
      store.remove(key);
    } else {
      store[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => store.remove(key);

  @override
  Future<void> deleteAll({
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => store.clear();

  @override
  Future<bool> containsKey({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => store.containsKey(key);
}

const _summary = DashboardSummary(
  employee: Employee(
    id: 'emp-1',
    name: 'Umair Shafique',
    team: Team(
      id: 'team-1',
      name: 'Centralized Tech',
      functionalTeamType: 'survey',
    ),
  ),
);

const Map<String, Object?> _pendingPageMap = {
  'data': [
    {
      'id': 'req-1',
      'request_number': 'CRQ-20261125-N2ON1HQK',
      'status': 'installation_assigned',
      'customer_name': 'test',
    },
  ],
  'meta': {'current_page': 1, 'per_page': 15, 'total': 1, 'last_page': 1},
};

GoRouter _router() {
  return GoRouter(
    initialLocation: Routes.dashboard,
    routes: [
      GoRoute(
        path: Routes.dashboard,
        builder: (context, state) => TeamDashboardScreen(
          featureName: 'Survey',
          defaultEmployeeLabel: 'Survey Employee',
          defaultTeamLabel: 'Survey Team',
          listRoute: Routes.surveyList,
          detailRouteFor: Routes.surveyDetailFor,
          showNewRequest: true,
        ),
      ),
      GoRoute(
        path: Routes.fieldPaymentsHome,
        builder: (context, state) => const Text('field-payments-stub'),
      ),
    ],
  );
}

Future<ProviderContainer> _pumpDashboard(
  WidgetTester tester, {
  required bool canCollect,
}) async {
  final storage = SecureStorage(_InMemoryFlutterSecureStorage());
  final container = ProviderContainer(
    overrides: [
      secureStorageProvider.overrideWithValue(storage),
      notificationUnreadCountProvider.overrideWith((ref) async => 0),
      dashboardSummaryProvider.overrideWith((ref) async => _summary),
      dashboardAllRequestsCountProvider.overrideWith((ref) async => 3),
      dashboardOpenTicketCountProvider.overrideWith((ref) async => 0),
      dashboardInventoryCountProvider.overrideWith((ref) async => 47),
      dashboardWaitingOnuCountProvider.overrideWith((ref) async => 0),
      dashboardPendingAuthorizationProvider.overrideWith(
        (ref) async => ConnectionRequestPage.fromJson(_pendingPageMap),
      ),
      canCollectFieldPaymentsProvider.overrideWith((ref) async => canCollect),
      fieldPaymentsCustodyProvider.overrideWith((ref) async => 3525),
    ],
  );
  addTearDown(container.dispose);

  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: _router(),
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: ThemeMode.light,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('Field Payments tile shows with custody count when permitted', (
    tester,
  ) async {
    await _pumpDashboard(tester, canCollect: true);

    expect(find.text('Field Payments'), findsOneWidget);
    expect(find.text('Rs in custody'), findsOneWidget);
    expect(find.text('3525'), findsOneWidget);
    // The other five tiles are untouched by the gate.
    expect(find.text('Connection Flow'), findsOneWidget);
    expect(find.text('ONU Authorization'), findsOneWidget);
  });

  testWidgets('Field Payments tile is hidden without the permission', (
    tester,
  ) async {
    await _pumpDashboard(tester, canCollect: false);

    expect(find.text('Field Payments'), findsNothing);
    expect(find.text('Rs in custody'), findsNothing);
    // The other five tiles still render.
    expect(find.text('Connection Flow'), findsOneWidget);
    expect(find.text('ONU Authorization'), findsOneWidget);
  });

  testWidgets('Field Payments tile opens the collector home', (tester) async {
    await _pumpDashboard(tester, canCollect: true);

    await tester.tap(find.text('Field Payments'));
    await tester.pumpAndSettle();
    expect(find.text('field-payments-stub'), findsOneWidget);
  });

  test('gate reads the stored permission list', () async {
    final backing = _InMemoryFlutterSecureStorage();
    final storage = SecureStorage(backing);

    // Nothing stored (legacy session) → hidden.
    expect(await storage.getPermissions(), isNull);

    await storage.savePermissions(['field_payment.collect', 'menu:tickets.index']);
    final permissions = await storage.getPermissions();
    expect(permissions, contains('field_payment.collect'));

    await storage.savePermissions(['menu:tickets.index']);
    expect(
      (await storage.getPermissions())!.contains('field_payment.collect'),
      isFalse,
    );

    // Logout clears the permissions with the rest of the session.
    await storage.saveSession(
      token: 'employee_token_here',
      tokenType: 'Bearer',
      expiresAt: '2099-10-10T11:00:00.000000Z',
      employeeId: 'e-1',
      employeeName: 'Umair Shafique',
      employeeEmail: 'u@x.pk',
      functionalTeamType: 'survey',
      teamName: 'Centralized Tech',
    );
    await storage.savePermissions(['field_payment.collect']);
    expect(await storage.getPermissions(), contains('field_payment.collect'));
    await storage.clearSession();
    expect(await storage.getPermissions(), isNull);
  });
}
