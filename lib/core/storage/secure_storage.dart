import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../network/api_exceptions.dart';

/// Wraps [FlutterSecureStorage] and owns the exact keys (and their JSON
/// shape) used to persist the auth session and employee context after login.
///
/// `functional_team_type` is stored separately so the router can decide which
/// dashboard shell to show without decoding the whole employee record.
class SecureStorage {
  SecureStorage(this._storage);

  final FlutterSecureStorage _storage;

  // Keys
  static const _kToken = 'auth.token';
  static const _kTokenType = 'auth.token_type';
  static const _kExpiresAt = 'auth.expires_at';
  static const _kEmployeeId = 'employee.id';
  static const _kEmployeeName = 'employee.name';
  static const _kEmployeeEmail = 'employee.email';
  static const _kTeamType = 'employee.functional_team_type';
  static const _kTeamTypes = 'employee.functional_team_types';
  static const _kTeamName = 'employee.team_name';
  static const _kBranchName = 'employee.branch_name';
  static const _kSubBranchId = 'employee.sub_branch_id';
  static const _kSubBranchName = 'employee.sub_branch_name';
  static const _kThemeMode = 'ui.theme_mode';
  static const _kRememberDevice = 'ui.remember_device';

  // Scanner session keys (ISPFINAL §1): a separate session that must NEVER
  // share keys with the employee session. Employee logout must never wipe
  // these, and scanner logout must never wipe the employee session.
  static const _kScannerToken = 'scanner.token';
  static const _kScannerTokenType = 'scanner.token_type';
  static const _kScannerExpiresAt = 'scanner.expires_at';
  static const _kScannerAccountId = 'scanner.account_id';
  static const _kScannerAccountName = 'scanner.account_name';

  // Login `permissions` (D26): the server permission list from `POST /login`
  // (and refreshed from `GET /me`), JSON-encoded. An employee-session key —
  // cleared with the session — so the Field Payments tile gate never reads
  // a previous employee's permissions.
  static const _kPermissions = 'employee.permissions';

  // Customer-portal session keys (D26): a third independent session that
  // must NEVER share keys with the employee or scanner session. Customer
  // login must never overwrite the employee token, and employee/scanner
  // logout must never wipe these (and vice versa).
  static const _kCustomerToken = 'customer.token';
  static const _kCustomerTokenType = 'customer.token_type';
  static const _kCustomerExpiresAt = 'customer.expires_at';
  static const _kCustomerId = 'customer.customer_id';
  static const _kCustomerName = 'customer.customer_name';
  static const _kCustomerNumber = 'customer.customer_number';

  /// Every key owned by the employee session. [clearSession] deletes exactly
  /// these — never `deleteAll()`, which would also wipe `scanner.*` keys and
  /// `ui.theme_mode`.
  static const _employeeKeys = <String>[
    _kToken,
    _kTokenType,
    _kExpiresAt,
    _kEmployeeId,
    _kEmployeeName,
    _kEmployeeEmail,
    _kTeamType,
    _kTeamTypes,
    _kTeamName,
    _kBranchName,
    _kSubBranchId,
    _kSubBranchName,
    _kPermissions,
  ];

  /// Every key owned by the scanner session.
  static const _scannerKeys = <String>[
    _kScannerToken,
    _kScannerTokenType,
    _kScannerExpiresAt,
    _kScannerAccountId,
    _kScannerAccountName,
  ];

  /// Every key owned by the customer-portal session (D26).
  static const _customerKeys = <String>[
    _kCustomerToken,
    _kCustomerTokenType,
    _kCustomerExpiresAt,
    _kCustomerId,
    _kCustomerName,
    _kCustomerNumber,
  ];

  /// Persists the `functional_team_types` list (D18) as JSON. A `null` list
  /// clears any stale value from a previous login, mirroring the
  /// branch/sub-branch handling.
  Future<void> _writeTeamTypes(List<String>? types) async {
    if (types == null) {
      await _storage.delete(key: _kTeamTypes);
    } else {
      await _storage.write(key: _kTeamTypes, value: jsonEncode(types));
    }
  }

  // Session
  Future<void> saveSession({
    required String token,
    required String tokenType,
    required String? expiresAt,
    required String employeeId,
    required String employeeName,
    required String? employeeEmail,
    required String functionalTeamType,
    List<String>? functionalTeamTypes,
    required String? teamName,
    String? branchName,
    String? subBranchId,
    String? subBranchName,
  }) async {
    await _storage.write(key: _kToken, value: token);
    await _storage.write(key: _kTokenType, value: tokenType);
    if (expiresAt != null) await _storage.write(key: _kExpiresAt, value: expiresAt);
    await _storage.write(key: _kEmployeeId, value: employeeId);
    await _storage.write(key: _kEmployeeName, value: employeeName);
    if (employeeEmail != null) await _storage.write(key: _kEmployeeEmail, value: employeeEmail);
    await _storage.write(key: _kTeamType, value: functionalTeamType);
    await _writeTeamTypes(functionalTeamTypes);
    if (teamName != null) await _storage.write(key: _kTeamName, value: teamName);
    // A null branch/sub-branch clears any stale value from a previous login.
    if (branchName == null) {
      await _storage.delete(key: _kBranchName);
    } else {
      await _storage.write(key: _kBranchName, value: branchName);
    }
    if (subBranchId == null) {
      await _storage.delete(key: _kSubBranchId);
    } else {
      await _storage.write(key: _kSubBranchId, value: subBranchId);
    }
    if (subBranchName == null) {
      await _storage.delete(key: _kSubBranchName);
    } else {
      await _storage.write(key: _kSubBranchName, value: subBranchName);
    }
  }

  Future<String?> getToken() => _storage.read(key: _kToken);
  Future<String?> getTokenType() => _storage.read(key: _kTokenType);
  Future<String?> getExpiresAt() => _storage.read(key: _kExpiresAt);
  Future<String?> getEmployeeId() => _storage.read(key: _kEmployeeId);
  Future<String?> getEmployeeName() => _storage.read(key: _kEmployeeName);
  Future<String?> getFunctionalTeamType() => _storage.read(key: _kTeamType);

  /// The stored `functional_team_types` list (D18), JSON-encoded by
  /// [_writeTeamTypes]. `null` when nothing was ever stored (legacy
  /// sessions) or the stored value does not decode to a list of strings —
  /// callers must treat `null` as "unknown", never as "no stages".
  Future<List<String>?> getFunctionalTeamTypes() async {
    final raw = await _storage.read(key: _kTeamTypes);
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      return decoded.whereType<String>().toList();
    } catch (_) {
      return null;
    }
  }
  Future<String?> getTeamName() => _storage.read(key: _kTeamName);
  Future<String?> getBranchName() => _storage.read(key: _kBranchName);
  Future<String?> getSubBranchId() => _storage.read(key: _kSubBranchId);
  Future<String?> getSubBranchName() => _storage.read(key: _kSubBranchName);

  /// Persists the server permission list (D26) as JSON. A `null` list
  /// clears any stale value from a previous login. Callers must treat a
  /// `null` read as "unknown", never as "no permissions" — the gate
  /// hides the tile either way, but the two cases differ on refresh.
  Future<void> savePermissions(List<String>? permissions) async {
    if (permissions == null) {
      await _storage.delete(key: _kPermissions);
    } else {
      await _storage.write(key: _kPermissions, value: jsonEncode(permissions));
    }
  }

  /// The stored permission list (D26), JSON-encoded by [savePermissions].
  /// `null` when nothing was ever stored (legacy sessions) or the stored
  /// value does not decode to a list of strings.
  Future<List<String>?> getPermissions() async {
    final raw = await _storage.read(key: _kPermissions);
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      return decoded.whereType<String>().toList();
    } catch (_) {
      return null;
    }
  }

  // Scanner session (mirrors the employee session above, own keys only).
  Future<void> saveScannerSession({
    required String token,
    required String tokenType,
    required String? expiresAt,
    required String? accountId,
    required String? accountName,
  }) async {
    await _storage.write(key: _kScannerToken, value: token);
    await _storage.write(key: _kScannerTokenType, value: tokenType);
    if (expiresAt != null) await _storage.write(key: _kScannerExpiresAt, value: expiresAt);
    if (accountId != null) await _storage.write(key: _kScannerAccountId, value: accountId);
    if (accountName != null) await _storage.write(key: _kScannerAccountName, value: accountName);
  }

  Future<String?> getScannerToken() => _storage.read(key: _kScannerToken);
  Future<String?> getScannerTokenType() => _storage.read(key: _kScannerTokenType);
  Future<String?> getScannerExpiresAt() => _storage.read(key: _kScannerExpiresAt);
  Future<String?> getScannerAccountId() => _storage.read(key: _kScannerAccountId);
  Future<String?> getScannerAccountName() => _storage.read(key: _kScannerAccountName);

  /// True when a scanner bearer token exists AND its persisted expiry has
  /// not passed. An expired scanner token is not a live session (D3) —
  /// the router guard and scanner restore must see `false`, never admit
  /// a dead token. Unparseable / missing `expires_at` is lenient (not
  /// expired), mirroring [hasExpiredToken].
  Future<bool> isScannerLoggedIn() async {
    final token = await getScannerToken();
    if (token == null) return false;
    return !(await hasExpiredScannerToken());
  }

  /// Scanner counterpart of [hasExpiredToken]: true when the stored
  /// scanner token's persisted expiry has passed.
  Future<bool> hasExpiredScannerToken() async {
    final raw = await getScannerExpiresAt();
    if (raw == null) return false;
    final expiry = DateTime.tryParse(raw);
    if (expiry == null) return false;
    return expiry.isBefore(DateTime.now().toUtc());
  }

  /// Refreshes the stored scanner account identity without touching the
  /// token (mirror of [updateEmployeeContext]).
  Future<void> updateScannerAccount({
    required String? accountId,
    required String? accountName,
  }) async {
    if (accountId == null) {
      await _storage.delete(key: _kScannerAccountId);
    } else {
      await _storage.write(key: _kScannerAccountId, value: accountId);
    }
    if (accountName == null) {
      await _storage.delete(key: _kScannerAccountName);
    } else {
      await _storage.write(key: _kScannerAccountName, value: accountName);
    }
  }

  /// Round-trip persistence check for the scanner session (mirror of
  /// [verifySessionPersistence]).
  Future<void> verifyScannerSessionPersistence() async {
    final token = await getScannerToken();
    if (token == null || token.isEmpty) {
      throw const SessionPersistenceException();
    }
  }

  /// Deletes ONLY the scanner session keys. The employee session and the
  /// theme choice are untouched.
  Future<void> clearScannerSession() async {
    for (final key in _scannerKeys) {
      await _storage.delete(key: key);
    }
  }

  // Customer-portal session (D26 — mirrors the scanner session above,
  // own keys only).

  Future<void> saveCustomerSession({
    required String token,
    required String tokenType,
    required String? expiresAt,
    required String? customerId,
    required String? customerName,
    required String? customerNumber,
  }) async {
    await _storage.write(key: _kCustomerToken, value: token);
    await _storage.write(key: _kCustomerTokenType, value: tokenType);
    if (expiresAt != null) await _storage.write(key: _kCustomerExpiresAt, value: expiresAt);
    if (customerId != null) {
      await _storage.write(key: _kCustomerId, value: customerId);
    } else {
      await _storage.delete(key: _kCustomerId);
    }
    if (customerName != null) {
      await _storage.write(key: _kCustomerName, value: customerName);
    } else {
      await _storage.delete(key: _kCustomerName);
    }
    if (customerNumber != null) {
      await _storage.write(key: _kCustomerNumber, value: customerNumber);
    } else {
      await _storage.delete(key: _kCustomerNumber);
    }
  }

  Future<String?> getCustomerToken() => _storage.read(key: _kCustomerToken);
  Future<String?> getCustomerTokenType() => _storage.read(key: _kCustomerTokenType);
  Future<String?> getCustomerExpiresAt() => _storage.read(key: _kCustomerExpiresAt);
  Future<String?> getCustomerId() => _storage.read(key: _kCustomerId);
  Future<String?> getCustomerName() => _storage.read(key: _kCustomerName);
  Future<String?> getCustomerNumber() => _storage.read(key: _kCustomerNumber);

  /// True when a customer bearer token exists but its persisted expiry has
  /// passed (D3 rule, mirrored from the employee/scanner sessions).
  Future<bool> hasExpiredCustomerToken() async {
    final raw = await getCustomerExpiresAt();
    if (raw == null) return false;
    final expiry = DateTime.tryParse(raw);
    if (expiry == null) return false;
    return expiry.isBefore(DateTime.now().toUtc());
  }

  /// True when a customer bearer token exists AND its persisted expiry has
  /// not passed. An expired token is not a live session.
  Future<bool> isCustomerLoggedIn() async {
    final token = await getCustomerToken();
    if (token == null) return false;
    return !(await hasExpiredCustomerToken());
  }

  /// Round-trip persistence check for the customer session (mirror of
  /// [verifyScannerSessionPersistence]).
  Future<void> verifyCustomerSessionPersistence() async {
    final token = await getCustomerToken();
    if (token == null || token.isEmpty) {
      throw const SessionPersistenceException();
    }
  }

  /// Deletes ONLY the customer session keys. The employee session, the
  /// scanner session and the theme choice are untouched.
  Future<void> clearCustomerSession() async {
    for (final key in _customerKeys) {
      await _storage.delete(key: key);
    }
  }

  /// Persisted UI theme choice: 'light', 'dark', or null/'system'.
  Future<String?> getThemeMode() => _storage.read(key: _kThemeMode);

  Future<void> setThemeMode(String? value) {
    if (value == null) return _storage.delete(key: _kThemeMode);
    return _storage.write(key: _kThemeMode, value: value);
  }

  /// Persisted "remember this handheld unit" choice on the employee login
  /// (D12). `null` = never chosen; the login screen defaults to ON then.
  /// A `ui.*` key, so employee logout / 401 never wipes it.
  Future<bool?> getRememberDevice() async {
    final raw = await _storage.read(key: _kRememberDevice);
    if (raw == null) return null;
    return raw == 'true';
  }

  Future<void> setRememberDevice(bool value) =>
      _storage.write(key: _kRememberDevice, value: value ? 'true' : 'false');

  Future<void> updateEmployeeContext({
    required String employeeId,
    required String employeeName,
    required String? employeeEmail,
    required String functionalTeamType,
    List<String>? functionalTeamTypes,
    required String? teamName,
    String? branchName,
    String? subBranchId,
    String? subBranchName,
  }) async {
    await _storage.write(key: _kEmployeeId, value: employeeId);
    await _storage.write(key: _kEmployeeName, value: employeeName);
    if (employeeEmail == null) {
      await _storage.delete(key: _kEmployeeEmail);
    } else {
      await _storage.write(key: _kEmployeeEmail, value: employeeEmail);
    }
    await _storage.write(key: _kTeamType, value: functionalTeamType);
    await _writeTeamTypes(functionalTeamTypes);
    if (teamName == null) {
      await _storage.delete(key: _kTeamName);
    } else {
      await _storage.write(key: _kTeamName, value: teamName);
    }
    if (branchName == null) {
      await _storage.delete(key: _kBranchName);
    } else {
      await _storage.write(key: _kBranchName, value: branchName);
    }
    if (subBranchId == null) {
      await _storage.delete(key: _kSubBranchId);
    } else {
      await _storage.write(key: _kSubBranchId, value: subBranchId);
    }
    if (subBranchName == null) {
      await _storage.delete(key: _kSubBranchName);
    } else {
      await _storage.write(key: _kSubBranchName, value: subBranchName);
    }
  }

  /// True when a bearer token exists but its persisted expiry has passed.
  Future<bool> hasExpiredToken() async {
    final raw = await getExpiresAt();
    if (raw == null) return false;
    final expiry = DateTime.tryParse(raw);
    if (expiry == null) return false;
    return expiry.isBefore(DateTime.now().toUtc());
  }

  /// Round-trip persistence check for the post-login readiness gate.
  ///
  /// The login flow must not navigate to any protected screen until the token
  /// it just wrote is confirmed readable from storage. A `null`/empty read or
  /// a team-type write that did not stick throws, which the login flow treats
  /// as a failed login instead of a half-persisted session. On the platform
  /// plugins (Android Keystore / iOS Keychain) a write future completing does
  /// not guarantee the value is durable — only a read-back can confirm it.
  Future<void> verifySessionPersistence({
    required String expectedTeamType,
  }) async {
    final token = await getToken();
    if (token == null || token.isEmpty) {
      throw const SessionPersistenceException();
    }
    final teamType = await getFunctionalTeamType();
    if (teamType == null || teamType.isEmpty) {
      throw const SessionPersistenceException();
    }
  }

  /// True when a bearer token exists AND its persisted expiry has not
  /// passed. An expired token is not a live session (D3) — the router
  /// guard must see `false`, never admit a dead token. Unparseable /
  /// missing `expires_at` is lenient (not expired), mirroring
  /// [hasExpiredToken]; the boot gate still consults [hasExpiredToken]
  /// directly and clears the expired token itself.
  Future<bool> isLoggedIn() async {
    final token = await getToken();
    if (token == null) return false;
    return !(await hasExpiredToken());
  }

  /// Listeners notified when the employee session is cleared via
  /// [clearSession] (manual logout, central 401 handling, boot-gate
  /// expiry drop). The storage layer cannot invalidate Riverpod
  /// providers directly, so per-session in-memory state (D5: the
  /// sub-branch scope) subscribes here instead of being moved into
  /// secure storage — the scope stays in-memory-only, it just learns
  /// when its session ends. Scanner clears deliberately do NOT notify:
  /// the sub-branch scope belongs to the employee session only.
  final Set<void Function()> _sessionClearedListeners = <void Function()>{};

  void addSessionClearedListener(void Function() listener) {
    _sessionClearedListeners.add(listener);
  }

  void removeSessionClearedListener(void Function() listener) {
    _sessionClearedListeners.remove(listener);
  }

  /// Deletes ONLY the employee session keys (`auth.*` / `employee.*`).
  /// Scanner keys (`scanner.*`) and the theme choice (`ui.theme_mode`) are
  /// deliberately left alone, so an employee logout/401 never signs the
  /// scanner out and never resets the theme.
  Future<void> clearSession() async {
    for (final key in _employeeKeys) {
      await _storage.delete(key: key);
    }
    for (final listener in _sessionClearedListeners.toList()) {
      listener();
    }
  }
}
