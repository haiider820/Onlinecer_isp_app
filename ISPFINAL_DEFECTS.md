# ISPFINAL — Defect list (critical testing, 2026-11-23)

**App:** Onlinecer ISP (Malik Fiber), `haiider820/Onlinecer_isp_app`
**Branch:** `feature/kit-navy-redesign`, remote tip `38908ab`
**Base URL:** `https://184-164-137-101.sslip.io/api/mobile` (changed 2026-11-24 — backend developer moved the server off the old `http://184.164.137.101/api/mobile`, which is dead; the 2026-11-23 "base URL never changes" rule is superseded)
**Status:** 14 defects (2 blocker, 7 major, 5 minor). **ALL FIXED 2026-11-23 in the local tree (not pushed)** — D0 (bounce) + D1–D13, verified by the full suite (338 pass, 1 pre-existing fail) and `flutter analyze` 0 issues. Each section below carries its fix + test evidence.
**How found:** widget tests with faked network (never a live server) in `test/ispfinal_adversarial/` — 91 tests, 78 pass, 13 fail at discovery. After the fixes all 13 DEFECT tests pass; the full suite is 338 pass / 1 fail (pre-existing `test/installation/complete_installation_flow_test.dart`, fails to load — imports non-existent files; unrelated). `flutter analyze lib --no-pub`: 0 issues.

---

## D0 — BLOCKER — FIXED — Scanner-login link bounced back instead of opening the scanner form

- **Flow:** Scanner login (the bug Haider reported 2026-11-23 ~15:44 PKT).
- **Repro:** On the phone, with an employee token in storage, tap "Device scanner? Sign in here" on the login page → lands on the dashboard (and, via the chain below, can end up back on login), never reaches the scanner form.
- **Expected:** The scanner login form.
- **Actual (pre-fix):** Bounced to `/dashboard`.
- **Root cause (proven by failing-then-passing test):** `lib/core/router/app_router.dart:137-139` (pre-fix) — the redirect's scanner-login branch ran whenever EITHER session existed:
  ```dart
  if (onScannerLogin) {
    return scannerLoggedIn ? Routes.scannerHome : Routes.dashboard;
  }
  ```
  `isScannerLoggedIn()` (`lib/core/storage/secure_storage.dart:127`) is pure token-presence, so any user with an employee token stored was bounced to `/dashboard` and could never reach the scanner form. A second defect surfaced while fixing: the redirect also bounced on token presence alone to `/scanner/home` — a stale scanner token that 401s on `GET /me` sent the user to a scanner home with no session to show. The redirect cannot verify a token; only `ScannerLoginScreen._tryRestore` can, via real `GET /me`.
- **The "login, not dashboard" half:** `DashboardShell` never navigates to login; `SessionTeamGuard` bounces to `/dashboard`, never login. The only automatic path back to `/login` found is D2 (`lib/main.dart:30` rebuilds the router in `build()`, resetting navigation to `/boot`). Likely bridge on Haider's phone: redirect → dashboard on a stale employee session → dashboard `GET /dashboard` 401 → session cleared → next boot/rebuild lands on login.
- **Fix (in the tree, not pushed):** `lib/core/router/app_router.dart:137-155` — the `onScannerLogin` branch now always returns `null`; the scanner form is only ever reached by an explicit tap, and `_tryRestore` proves the token with `GET /me`, forwarding to scanner home only when it verifies, otherwise showing the form.
- **Tests:** new `test/routing/scanner_login_redirect_test.dart` — 6/6 pass (pre-fix, 2 failed: employee-only tap and stale-scanner-token tap both landed on the dashboard). Existing auth + routing suites: 38/38 pass. Full suite: 230 pass, 1 fail (pre-existing `test/installation/complete_installation_flow_test.dart`, fails to load — imports non-existent files; unrelated).
- **Needs:** app fix — DONE, awaiting push with the rest of this round.

---

## D1 — BLOCKER — FIXED 2026-11-23 — Scanner logout doesn't stick; scanner form unreachable until app restart

- **Flow:** Scanner login / logout.
- **Repro:** Seed a scanner session → scanner home → tap Sign out → lands on staff login → tap "Device scanner? Sign in here" → bounces straight back to staff login, never shows the form.
- **Expected:** The scanner login form.
- **Actual:** Redirect loop to staff login.
- **Evidence:** `lib/features/device_scan/presentation/scanner_providers.dart` — `scannerSessionProvider` is a plain non-`autoDispose` `FutureProvider`, never invalidated in `ScannerAuthController.logout()` (lines 76–88) or anywhere (only the home error-state Retry invalidates it); `lib/features/device_scan/presentation/scanner_login_screen.dart:62` `_tryRestore` reads the cached value. Tests: `DEFECT: after scanner logout, scannerSessionProvider still returns the old session` (container: storage cleared but provider still returns session, 0 new network calls) + widget test failing at the re-tap step.
- **Fix (2026-11-23):** `lib/features/device_scan/presentation/scanner_providers.dart:103-130` — `ScannerAuthController.logout()` now does `ref.refresh(scannerSessionProvider)` BEFORE the storage clear (forces a synchronous rebuild while the token is still stored, so the restore hits the network) and `ref.invalidate(scannerSessionProvider)` AFTER it. A lone post-clear invalidate was verified insufficient (Riverpod 2.6.1: invalidate only schedules a refresh; every `read` flushes it synchronously). `lib/features/device_scan/presentation/scanner_home_screen.dart:102-111` — sign-out now navigates to `Routes.login` (staff login) instead of `Routes.scannerLogin`. **Behaviour change:** sign-out fires one `GET /me` before clearing and lands on the staff login; the scanner form is one tap away via "Device scanner? Sign in here". **Tests:** `adversarial_auth_scanner_test.dart` 20/20 (incl. the D1 DEFECT test), full suite green.

## D2 — BLOCKER — FIXED 2026-11-23 — Router rebuilt inside `build()` resets navigation

- **Flow:** Any deep screen (navigation stability).
- **Repro (widget test, real app + counting fake `GET /me`):** log in → `/survey/requests` → toggle theme → user is back on the dashboard; `GET /me` fired twice.
- **Expected:** Stay on the list, no re-verification.
- **Actual:** New GoRouter at `/boot`, boot re-runs, deep screen gone.
- **Evidence:** `lib/main.dart:30` builds `buildAppRouter()` inside `IspOnlinecerApp.build()`, which watches `themeModeProvider`. This is also the only automatic path back to `/login` found (see D0).
- **Fix (2026-11-23):** `lib/main.dart` — `IspOnlinecerApp` converted from `ConsumerWidget` to `ConsumerStatefulWidget`; the router is built once as `late final GoRouter _router = buildAppRouter(storage: widget.storage)` and `build()` only watches `themeModeProvider`. Boot gate and redirect behaviour untouched. **Tests:** `adversarial_router_rebuild_test.dart` + `adversarial_branding_shell_test.dart` 6/6 (theme toggle stays on `/survey/requests` with exactly 1 `GET /me`), full suite green.

## D3 — MAJOR — FIXED 2026-11-23 — Expired tokens still count as logged in

- **Flow:** Session / expiry.
- **Repro:** Session with `expires_at` 2020 → `isLoggedIn()` returns `true`, `hasExpiredToken()` returns `true`.
- **Expected:** `isLoggedIn()` returns `false` for an expired token.
- **Actual:** Router guard admits expired sessions; scanner restore sends a dead token to the scanner home first.
- **Evidence:** `lib/core/storage/secure_storage.dart` — `isLoggedIn()` / `isScannerLoggedIn()` check token presence only; only the boot gate consults `hasExpiredToken()`.
- **Fix (2026-11-23):** `lib/core/storage/secure_storage.dart:127-148,270-278` — `isLoggedIn()` / `isScannerLoggedIn()` now return false for an expired token (new `hasExpiredScannerToken()` mirroring `hasExpiredToken()`; unparseable/missing `expires_at` stays lenient). Boot gate untouched. `lib/features/device_scan/data/scanner_repository.dart:90-99` — `restoreSession()` short-circuits an expired scanner token (clears it locally, returns null, no `GET /me`), so an expired token never bounces to a dead scanner home, including offline. **Fixture:** `test/auth/auth_repository_test.dart:91-96` — the pre-existing `loginJson()` fixture carried `expires_at` 2026-10-10 (now past); bumped to 2099-10-10 with a comment. **Tests:** `adversarial_expiry_security_test.dart` 9/9, full suite green.

## D4 — MAJOR — FIXED 2026-11-23 — `_loggingOut` guard is a no-op

- **Flow:** Security / 401 handling.
- **Repro:** Source-level proof (could not execute end-to-end: no Dio injection seam — itself a testability gap). Concurrent 401s both pass the guard and both clear/redirect.
- **Expected:** Second concurrent 401 suppressed while the first logout is in flight.
- **Actual:** Flag is clear before the async clear finishes.
- **Evidence:** `lib/core/network/api_client.dart:145–153` — sets `_loggingOut = true`, fires `unawaited(_onUnauthorized())`, sets `false` synchronously.
- **Fix (2026-11-23):** `lib/core/network/api_client.dart:145-163` — `unawaited(_onUnauthorized().whenComplete(() => _loggingOut = false))`; the flag now stays set until the async clear finishes and resets on failure too (a failed clear never wedges the guard). No Dio injection seam built. **Tests:** `adversarial_expiry_security_test.dart` 9/9, full suite green.

## D5 — MAJOR — FIXED 2026-11-23 — 401 logout leaves the sub-branch scope in place

- **Flow:** Sub-branch selector / session.
- **Repro:** Select sub-branch `b`, then `clearSession()` (exactly what the 401 path does) → selection still `b`, `canProceed` still true.
- **Expected:** Scope dropped on session clear.
- **Actual:** The next employee's session can inherit the previous scope.
- **Evidence:** `ApiClient` 401 handling only calls `storage.clearSession()`; `invalidateSubBranchState` is called only from the manual dashboard logout (`lib/features/dashboard/presentation/team_dashboard_screen.dart:148`).
- **Fix (2026-11-23):** the DEFECT test invokes `storage.clearSession()` directly, so the drop is triggered by `clearSession()` itself. `lib/core/storage/secure_storage.dart:283-309` — `SecureStorage` gained a session-cleared listener registry (`add/removeSessionClearedListener`), notified at the end of `clearSession()` only. `lib/features/lookups/presentation/sub_branch_providers.dart:24-58` — `selectedSubBranchProvider` is now a `NotifierProvider<SelectedSubBranchNotifier, String?>` (same read/write API) whose build subscribes and, on clear, drops the selection and invalidates the cached list. Scope stays in-memory in Riverpod (not moved into secure storage). Scanner clears never notify, so scanner logout can't drop employee scope. Manual dashboard logout unchanged. **Tests:** `adversarial_sub_branch_test.dart` 14/14, full suite green.

## D6 — MAJOR — FIXED 2026-11-23 — Create submit with no sub-branch scope still POSTs

- **Flow:** Create request.
- **Repro:** Valid draft + `submit(subBranchId: null)` → 201, `createCalls == 1`.
- **Expected:** Refused before POST with an error.
- **Actual:** POSTs without the scope; the screen gates on `canProceed`, but the controller (the last line of defence) doesn't enforce it.
- **Evidence:** `lib/features/connection_requests/presentation/create_request_providers.dart` — `submit()` never checks `subBranchId == null`; it just omits the field.
- **Fix (2026-11-23):** `lib/features/connection_requests/presentation/create_request_providers.dart:287` — `CreateRequestController.submit()` now refuses before POST when `subBranchId == null`: sets `errorMessage: 'Select a sub-branch before submitting.'` and returns `null` (0 network calls). The check sits after draft validation so field errors still surface first; the valid-scope path is unchanged. **Tests:** `adversarial_create_request` DEFECT tests pass, full suite green.

## D7 — MAJOR — FIXED 2026-11-23 — `allowed_actions` with only unknown values drops the valid singular fallback

- **Flow:** Detail / stage buttons.
- **Repro:** `allowed_actions: ["some_future_action"]` + `allowed_action: "complete_survey"` → `actions` yields `[]`, every stage button disappears.
- **Expected:** Fall back to singular when the plural parses to empty.
- **Actual:** Non-empty plural list is parsed, unknowns dropped, no fallback.
- **Evidence:** `lib/models/connection_request.dart` — `actions` getter.
- **Fix (2026-11-23):** `lib/models/connection_request.dart:124` — the `actions` getter now parses the plural and returns it only when at least one known action parses; when it parses to zero known actions it falls back to the singular `allowed_action` (previously `[]`). Plural-with-known-values behaviour and wire values unchanged. A pre-existing model test that pinned the old behaviour (plural-only-unknown + valid singular → empty) was updated to expect the fallback. **Tests:** `adversarial_detail_olt` DEFECT tests pass; 14 new tests (model + repo + controller + widget), full suite green.

### D7 extension — `review_survey` (backend doc `~/workspace/user/files/MOBILE-API-REPLY-survey-inventory-review.txt`, folded into D7 per Haider)
- **Known action:** `ConnectionRequestAction.reviewSurvey` added (`lib/models/connection_request.dart:24,35,48`, wire value `'review_survey'`); the D7 fallback keeps it (plural-only-unknown + singular `review_survey` → `[reviewSurvey]`).
- **Review button:** `lib/features/survey/presentation/survey_request_detail_screen.dart:73,751` — `canReviewSurvey = detail.actions.contains(reviewSurvey)`, driven by `allowed_action`, never status; the sticky shelf shows a **"Review"** button (replaces "Complete Survey"; mutually exclusive per backend). New route `Routes.reviewSurvey` (`/survey/requests/:id/review-survey`, `app_router.dart:270`), same `SubmitSurveyScreen` in review mode.
- **Review submit, same endpoint:** `POST /connection-requests/{id}/complete-survey` — new optional `feasibilityStatus` threaded through network/repository/providers (`submit_survey_network.dart:22,47`, `submit_survey_repository.dart:54`, `submit_survey_providers.dart:50,58`); `isReview: true` → `'feasible'`, normal submit passes nothing. Body is `survey_feasibility_status: "feasible"` + `survey_notes` on both JSON and multipart (voice_note) paths. **Doc-vs-code note:** the doc's step-2 example shows a normal survey sending `requested_items`, but this app's submit flow never had an items picker and never sent them — so the review path omits them by construction. No new endpoint.
- **Review screen content:** new `lib/models/item_request.dart:13,47` — lenient `ItemRequest` / `ItemRequestItem` (status, approval_notes, requested-by team name, per-item name/unit/quantity_requested/quantity_approved; missing `items` → empty, bad quantities → null, never throws). `ConnectionRequest.itemRequests` (`connection_request.dart:81`). The detail screen shows an "Inventory Approval" card (`survey_request_detail_screen.dart:108,630`) when present.
- **List filter:** `GET /connection-requests?status=survey_review` already works at the network layer (optional `status` query param passes through verbatim) — but there is no status-filter UI in the list, so none was built in this round.
- **Codegen caveat:** `build_runner` regenerated `connection_request.freezed.dart` fine, but the scoped `json_serializable` run wrote 0 outputs and a full run was OOM-killed on the VM, so `connection_request.g.dart` was hand-updated in exact codegen style (verified by parsing tests). **A PC-side `flutter pub run build_runner build` should confirm it regenerates identically before/after the next build.**
- **Tests:** 14 new tests — model (`review_survey` plural/singular/fallback/unknown-dropped/status-vs-action + `item_requests` doc-example/absent/lenient), repo (review JSON + multipart bodies, normal submit omits feasibility), controller (`isReview` forwards feasible), widget (Review button shown / Complete Survey hidden, Inventory Approval card contents).

## D8 — MAJOR — FIXED 2026-11-23 — Back button mid-poll: polling continues up to 5 min after leaving; a second authorization is silently refused

- **Flow:** Authorize ONU / polling.
- **Repro (fakeAsync):** Submit req_1 → polling → elapse 9 s with no screen → 3 further job polls; submit for req_2 → no second POST and no error anywhere (`errorMessage` is null).
- **Expected:** Polling stops on leaving; a refused submit explains itself.
- **Actual:** Polling continues; the refusal is silent.
- **Evidence:** `authorizeOnuControllerProvider` is a plain (non-`autoDispose`) `NotifierProvider`; `AuthorizeOnuScreen.dispose()` only disposes text controllers and nothing invalidates the controller.
- **Fix (2026-11-23):** `lib/features/onu/presentation/authorize_onu_providers.dart` — `build()` registers `ref.onCancel` (lines 177–181): the screen is the provider's only listener, so when it is popped the timer stops and state resets to fresh idle; the in-flight server job is NOT cancelled, only screen-side polling. Deliberately NOT `autoDispose` (tried first — broke 4 existing tests: Riverpod 2.6.1 disposes a no-listener autoDispose provider on the next flush, resetting polling-test state). A refused submit now explains itself (lines 241–246): `errorMessage: 'An authorization job is already active.'`, surfaced in the screen's `_JobStatusCard`. `_disposed` flag (line 157, set in `onDispose`) with guards after every await, so in-flight work never touches state after dispose. Screen file untouched. **Tests:** `adversarial_authorize_test.dart` + `test/onu/` 32/32 (incl. both DEFECT tests); second authorization after leaving confirmed with a scratch test (deleted after the run), full suite green.

## D9 — MINOR — FIXED 2026-11-23 — `cancelWait` during submit is undone when the in-flight POST lands

- **Flow:** Authorize ONU / polling.
- **Repro:** Gate the POST, `cancelWait()` → `cancelled`, complete POST → `polling`.
- **Expected:** Cancel sticks.
- **Actual:** `_submit` doesn't re-check phase after `await call()`. Controller-level race only — the screen disables Stop while submitting, so users can't reach it today.
- **Evidence:** `lib/features/onu/presentation/authorize_onu_providers.dart` — `_submit`.
- **Fix (2026-11-23):** `lib/features/onu/presentation/authorize_onu_providers.dart:261-270` — `_submit` re-checks phase after `await call()`: if `cancelled`, it stays cancelled (no transition to polling) but keeps the landed `jobId`/`message`/`job`, so `resumePolling()` can still resume from it. Same guard in both catch blocks (lines 308, 317) so a failed POST landing after a cancel doesn't reset to idle. Screen behaviour unchanged (Stop still disabled while submitting). **Tests:** `adversarial_authorize_test.dart` + `test/onu/` 32/32, full suite green.

## D10 — MAJOR — FIXED 2026-11-23 — Valid session, unknown/empty team strands the user

- **Flow:** Dashboard shell.
- **Repro:** Log in with a session whose team is null/unknown → ComingSoon screen with no button of any kind — no logout, no back. Only escape is killing the app / clearing app data.
- **Expected:** A way out (e.g. Sign out).
- **Actual:** Stranded.
- **Evidence:** `lib/features/dashboard/dashboard_shell.dart` returns `ComingSoonScreen` for a null team; `lib/shared/widgets/coming_soon_screen.dart` has no button.
- **Fix (2026-11-23):** `lib/shared/widgets/coming_soon_screen.dart` — optional `VoidCallback? onSignOut`; when provided, a `FilledButton.icon` labelled **"Log out"** renders below the message (screens passing nothing render exactly as before). `lib/features/dashboard/dashboard_shell.dart` — the null-team branch passes `onSignOut: () => _signOut(context, ref)`, mirroring the dashboard header's logout path: `clearSession()` (employee keys only — scanner keys and theme untouched) + `invalidateSubBranchState(ref)` + `ref.invalidate(dashboardSummaryProvider)` + `context.go(Routes.login)`. **Tests:** `adversarial_branding_shell_test.dart` (with router-rebuild tests) 6/6, full suite green. No screenshot re-render (no ComingSoon shot exists in v4).

## D11 — MINOR — FIXED 2026-11-23 — Splash still says MALIK FIBER

- **Flow:** Branding (splash vs login).
- **Repro:** Open the app — splash shows MALIK FIBER while both logins are ISP 360.
- **Expected:** Consistent ISP 360 branding (wording per Haider).
- **Actual:** `lib/features/splash/presentation/splash_screen.dart:110` `'MALIK FIBER'`, line 339 `'Malik Telecom Infrastructure Group © 2025'`.
- **Fix (2026-11-23):** `lib/features/splash/presentation/splash_screen.dart:110` — `'MALIK FIBER'` → `'ISP 360'`; line 339 — `'Malik Telecom Infrastructure Group © 2025'` → `'ISP 360 © 2025'` (no invented legal/group name; code comment at line 100 updated likewise). **Tests:** `adversarial_branding_shell_test.dart` 6/6 (splash source contains `ISP 360`, no `MALIK FIBER` / `Malik Telecom Infrastructure Group`), full suite green. No screenshot re-render (no splash shot exists in v4).

## D12 — MINOR — FIXED 2026-11-23 — "Remember this handheld unit" is UI-only

- **Flow:** Employee login.
- **Repro:** Toggle it, dispose + remount the screen → resets to ON (proven by widget test).
- **Expected:** Persisted preference, or no toggle.
- **Actual:** Local `_rememberDevice` bool, never written to storage or read back.
- **Evidence:** `lib/features/auth/presentation/login_screen.dart:44,249–253`.
- **Fix (2026-11-23):** persisted (Haider chose the fix-all round, so the toggle was kept and wired, not removed). `lib/core/storage/secure_storage.dart` — new key `ui.remember_device` (follows the existing `ui.theme_mode` naming) with `getRememberDevice()` (`bool?`, null = never chosen) and `setRememberDevice(bool)`; a `ui.*` key, so `clearSession()` never wipes it. `lib/features/auth/presentation/login_screen.dart:43-56,249-260` — `_rememberDevice` is restored in `initState` (defaults to ON when never chosen) and written to secure storage on every tap. Login behaviour otherwise unchanged. The pre-existing test that pinned the buggy behaviour (asserted no `remember` key is ever written) was updated to assert the fixed behaviour. **Tests:** `adversarial_branding_shell_test.dart` 6/6, full suite green.

## D13 — MINOR — FIXED 2026-11-23 — Employee login double-tap fires two `POST /login`

- **Flow:** Employee login.
- **Repro:** Two rapid taps → 2 network calls, both succeed.
- **Expected:** Second tap ignored while a login is in flight.
- **Actual:** `AuthController.login` has no in-flight guard (unlike `AuthorizeOnuController`).
- **Evidence:** `lib/features/auth/presentation/providers.dart` — `AuthController.login`.
- **Fix (2026-11-23):** `lib/features/auth/presentation/providers.dart:63-100` — `AuthController` holds `_loginInFlight`; a second `login()` while one is in flight returns the same future (one POST, both callers get the response). Guard clears in `_performLogin`'s `finally`, so a failed attempt can always be retried. Same gap was present in scanner login and fixed the same way (`lib/features/device_scan/presentation/scanner_providers.dart:57-96`). The pre-existing test that pinned the buggy behaviour (`loginCalls == 2`) was flipped to assert `loginCalls == 1`, with retry-after-failure tests added for both controllers. **Tests:** `adversarial_auth_scanner_test.dart` 20/20, full suite green.

---

## D14 — BLOCKER — FIXED 2026-11-25 — Normal survey submit never sends `survey_feasibility_status`; the Complete Survey screen has no feasibility picker

- **Flow:** Survey → Complete Survey → Submit Survey.
- **Repro:** Fill notes/photos/checklist, tap Submit Survey → red banner "The survey feasibility status field is required." (server 422). No way to fill the field: the screen has no Feasible / Not feasible input anywhere.
- **Expected:** The screen collects the feasibility verdict; the POST carries `survey_feasibility_status` (`"feasible"` / `"not_feasible"`), plus `survey_not_feasible_reason` when not feasible.
- **Actual:** `submit_survey_providers.dart:58` passed `feasibilityStatus: isReview ? 'feasible' : null` — the field was sent only on the review path; a normal submit sent nothing. The screen had only Voice Note / Field Notes / Site Photos / Site Checklist.
- **Evidence:** Backend answers (2026-11-25): allowed values are ONLY `feasible` / `not_feasible`; a `not_feasible` verdict REQUIRES `survey_not_feasible_reason`; `requested_items` is OPTIONAL (omit is valid — no items picker built, per the answers).
- **Fix (2026-11-25):** `lib/features/survey/presentation/submit_survey_screen.dart` — "Feasibility" card above Field Notes (normal flow only; hidden in review mode), a `SegmentedButton` (Feasible / Not feasible) plus a "Reason (required)" field shown when Not feasible is picked. `lib/features/survey/presentation/submit_survey_providers.dart` — `submit()` gains `feasibilityStatus` + `notFeasibleReason` params and validates client-side before any network call (no pick → "Select whether the site is feasible."; not-feasible with no reason → "Add a reason why the site is not feasible."); review still forces `'feasible'` with no reason. `lib/features/survey/data/submit_survey_repository.dart` + `submit_survey_network.dart` — both JSON and multipart paths send `survey_feasibility_status` always and `survey_not_feasible_reason` only when the value is `'not_feasible'` (never when feasible). The pre-existing controller test that pinned "normal submit forwards nothing" was rewritten to the new contract. **Tests:** new `submit_survey_controller_review_test.dart` (5), `submit_survey_repository_test.dart` (+3 reason tests), `submit_survey_network_test.dart` (5 wire-level, via a capturing `ApiClient`), `submit_survey_feasibility_screen_test.dart` (5 widget tests incl. review-mode hiding); `survey_flow_test.dart` updated to pick Feasible before submitting.

## D15 — MAJOR — FIXED 2026-11-25 (partial — see limit) — Request Detail bottom shelf overflows at narrow width

- **Flow:** Request Detail (survey) bottom shelf.
- **Repro:** On a narrow phone the three-button row (Plan Route + Flag + Complete Survey) squeezes the Flag label vertical ("F I a g") and wraps/clips "Complete Survey" ("Comple te Survey", cut off at 52px).
- **Expected:** All three actions fit; "Complete Survey" renders fully on one line.
- **Actual:** `_BottomShelf` (`survey_request_detail_screen.dart:667-760`) laid out Plan Route at intrinsic width + Flag `Expanded` flex 1 + Complete Survey `Expanded` flex 2 at 52px height — too narrow for the labels.
- **Evidence:** Haider's phone screenshots, 2026-11-25 11:21 PKT.
- **Fix (2026-11-25):** `lib/features/survey/presentation/survey_request_detail_screen.dart` — the Flag button is now icon-only (52x52 `OutlinedButton` with the flag icon, same error colour/border and the same "not available yet" snackbar, `Semantics(label: 'Flag issue')`). Plan Route / Complete Survey labels, 52px height and button order are unchanged.
- **LIMIT (measured 2026-11-25, real Plus Jakarta Sans SemiBold metrics):** icon-only Flag alone does NOT make "Complete Survey" fit on one line at a real 360dp — the button gets 133.8dp but one line needs 185.6dp (icon 20 + gap 8 + text 117.6 + M3 icon-button padding 40). One line needs a screen ≥ 412dp; at 364–411dp the label renders on two clean lines without clipping; below 364dp it still clips to three lines. The one-line bar needs a follow-up decision (e.g. dropping the icon from Complete Survey too, or a tighter padding). The widget test runs at 600px (the test font renders ~2x wider than Jakarta Sans, so a 360px test viewport overflows even the fixed layout; 600px is the narrowest test width where the fixed shelf fits while the old one did not). **Tests:** new `detail_bottom_shelf_test.dart` (2: icon-only Flag + snackbar; verified to fail on the old code). **Phone check still needed:** confirm on Haider's phone whether the label now shows fully (one line on ≥412dp, two clean lines on 364–411dp) or still clips (<364dp).

## D16 — MAJOR — FIXED 2026-11-25 — Complete-installation sends `inventory_items`; the server only reads `items` (inventory usage silently dropped)

- **Flow:** Installation → Complete Installation with inventory rows.
- **Repro:** Submit an installation with inventory items → the server records no inventory usage (no error — the field is silently ignored).
- **Expected:** Inventory lines reach the server as `items`.
- **Actual:** `lib/features/installation/data/complete_installation_network.dart` sent `'inventory_items'` — a JSON array on the JSON path and a JSON-encoded string on the multipart path. The field name appears in no backend doc; the PDF doc lists `items[0][item_id]` / `items[0][quantity]`.
- **Evidence:** Backend answers (2026-11-25): the server reads `items`, NOT `inventory_items`. JSON: `"items": [{"item_id": "uuid", "quantity": 2}]`. Multipart: form fields `items[0][item_id]` / `items[0][quantity]`.
- **Fix (2026-11-25):** `lib/features/installation/data/complete_installation_network.dart` — JSON path now sends `"items": [{item_id, quantity}]`; multipart path now sends indexed `items[i][item_id]` / `items[i][quantity]` form fields (one index per line); all `inventory_items` sends removed (the unused `dart:convert` import dropped too). The `InventoryLine` record type and the repository/screen plumbing are unchanged; only the wire field name changed. `lib/features/installation/presentation/complete_installation_screen.dart:847` comment updated (`inventory_items` → `items`). **Tests:** new `complete_installation_network_test.dart` (4 wire-level tests via a capturing `ApiClient`: JSON `items` array, JSON no-lines, multipart indexed fields, multipart no-lines — all asserting `inventory_items` is never sent). Shared capture helper: `test/helpers/capturing_api_client.dart`.

## D17 — MAJOR — FIXED 2026-11-25 — Create-data ignores `default_team_flow_id` and flow stages; empty `team_flows` hides the section silently

- **Flow:** New Request → Team flow dropdown.
- **Repro:** Open New Request as Umair (centralized scope, backend default flow "Cent-Tech Support") → the Team flow dropdown shows "Choose a team flow" with nothing pre-selected, even though create-data returns `default_team_flow_id: "12218cba-88b3-4f84-9578-421af30f6a0d"` and that id is in `team_flows`. Open as the survey account (scoped, no flow configured) → the Team flow section vanishes entirely with no explanation.
- **Expected:** (1) The backend default is pre-selected when it names a flow in the returned list; (2) flow stages parse (`stage_assignments`: `stage_key` / `stage_label` / `stage_order` + assigned team) for workflow logic; (3) an empty `team_flows` shows a note that no flow is configured and the request will stay pending for flow assignment, without blocking the rest of the form; (4) a sub-branch change re-applies the new scope's default instead of keeping a stale one; (5) `team_flow_id` is sent on create exactly when a flow is selected.
- **Actual:** `CreateDataTeamFlow` had only `id` / `name` / `functional_team_type`; `default_team_flow_id` was parsed nowhere (zero matches in lib/ + test/); stage fields were parsed nowhere; the screen hid the dropdown whenever the list was empty; the controller kept whatever `teamFlowId` it had across a sub-branch change (a stale id from the old scope could be submitted even though the dropdown showed nothing selected).
- **Evidence:** Live create-data (2026-11-25 ~15:33 PKT, after the backend's flow deploy + the create-data 500 fix): `data: {customer_types, fat_nodes, plans, team_flows, default_team_flow_id}`. A flow is `{id, name, stage_assignments, teams}` — there is NO `functional_team_type` on the flow itself (kept only as a lenient fallback). `stage_assignments` is `[{stage_key, stage_label, stage_order, team}]`, `team` is `{id, name, code, functional_team_type, functional_team_types[], flow_order, is_active}`. Umair (centralized, sub_branch `c348df56-736f-4fa9-bd45-1f20635c11d7`): default `12218cba-88b3-4f84-9578-421af30f6a0d`, 2 flows — "Installation" (`763419f4-be54-4b7d-9855-b1cc0af8a547`, 5 stages survey(1)/installation(2)/fiber_splicing(3)/connection_verification(4) → Long Haul Team, closing(5) → Main Team Test) and "Cent-Tech Support" (all 5 stages → Centralized Tech). Survey account (scoped, sub_branch `c580f80f-550a-4374-ad80-0adb6d0c2efb`): `team_flows: []`, `default_team_flow_id: null` — no flow configured for that scope yet, NOT an app bug.
- **Fix (2026-11-25):** `lib/models/create_data.dart` — new lenient `CreateDataTeam` + `CreateDataStageAssignment` models; `CreateDataTeamFlow` gains `stage_assignments` + `teams` (functional_team_type kept, never required); `CreateData` gains `default_team_flow_id`; `stagesInOrder` extension sorts assignments by `stage_order` (unordered last) and `firstStage` reads the first stage — workflow logic keys on `stage_key`/`stage_order`, `stage_label` is display only, no flow/stage/team id or key is hardcoded anywhere. `lib/features/connection_requests/presentation/create_request_screen.dart` — `_buildForm` applies the backend default post-frame (same pattern as the customer-type fallback): only when nothing is selected yet and the default id is in this scope's list; if the current selection is not in the fresh list (sub-branch changed scope) it is replaced by the new scope's default or cleared — a manual pick that is still in the list is never overridden. Empty `team_flows` now renders a note under the "Team flow" label instead of hiding the section. The repository is unchanged: `team_flow_id` was already sent when non-null (`create_request_repository.dart:196`), so the pre-selected default is submitted and an unselected flow is omitted. **Generated files:** `create_data.freezed.dart` / `create_data.g.dart` were regenerated by build_runner on this VM (NOT hand-edited) — see the build_runner note below. **Tests:** new `test/connection_requests/create_request_team_flow_test.dart` (10: live-shape parsing incl. out-of-order stages + `stagesInOrder`, empty-list parsing, toJson round-trip, default pre-selected, no pre-selection for an unknown default id, no pre-selection with no default, empty-flows note, submit sends `team_flow_id` for the pre-selected default, submit omits it with no flow, sub-branch change re-applies the new scope's default). **Phone check still needed:** New Request as Umair must show "Cent-Tech Support" pre-selected; as the survey account it must show the pending-assignment note.
- **Build_runner note (2026-11-25, READ BEFORE PUSHING):** the first filtered `build_runner` run regenerated `create_data.freezed.dart` but left `create_data.g.dart` stale (0 outputs — stale asset graph), and deleting `.dart_tool/build` to clear it made build_runner DELETE all 36 generated files (18 `.freezed.dart` + 18 `.g.dart`) before writing 0 outputs. A full unfiltered rebuild then regenerated all 54 outputs correctly. Every regenerated file was verified byte-for-byte against the remote tip `5487b556` via blob-SHA comparison (all 57 files in `lib/models/`): the ONLY differences are the three intended `create_data.*` files — plus one line in `connection_request.g.dart`, where the fresh regen dropped the hand-edit from the D-batch (`'item_requests': instance.itemRequests?.map((e) => e.toJson()).toList()` → plain `instance.itemRequests`). That hand-edit was RESTORED verbatim, so `connection_request.g.dart` is byte-identical to remote again (SHA `b353a708…`). The hand-edit is NOT what the generator emits (no `explicitToJson` on the class, and nothing in the app calls `ConnectionRequest.toJson()`), so it will be dropped again on every regen — it must be re-applied after each `build_runner` run, or the team must decide to drop it deliberately / add `explicitToJson: true`. **PC must run `flutter pub run build_runner build` and confirm identical regen for `create_data.*`; any diff beyond version/header noise must be reported, not committed.**

## D18 — MAJOR — FIXED 2026-11-25 — After survey completion, an `installation_assigned` request opens only the read-only Survey detail; the Installation form never opens for a multi-stage user

- **Flow:** Survey dashboard → tap an `installation_assigned` request card.
- **Repro:** As Umair (session team "survey", team Centralized Tech owns all 5 stages): complete the survey on CRQ-20261125-N2ON1HQK → the request moves to `installation_assigned` under flow "Cent-Tech Support" → tap the card → the Survey detail screen opens (customer info, "Drop Route & Proximity — No location captured yet", "Assignment & Logistics — Stage installation assigned", only the Flag button). No Complete Installation form, no Authorize ONU button. Before the flow system this worked because survey and installation were done by different users on different teams.
- **Expected:** The detail screen follows the request's stage: an `installation_assigned` request opens the Installation detail (Complete Installation form + Authorize ONU button) for any user whose team owns the installation stage; same pattern for splicing / verification / closing; survey-stage requests still open the Survey detail; an unknown status falls back to the session team's detail route.
- **Actual:** Detail routing was decided by the viewer's session team, never by the request's stage or `allowed_actions`. The card tap pushed `detailRouteFor` from the session team's module (`team_dashboard_screen.dart:441-443`, `paginated_request_list_screen.dart:361-363` → `Routes.surveyDetailFor`), and `SessionTeamGuard` bounced any non-installation session team off `/installation/requests/:id` (`session_team_guard.dart:36-38`). The Survey detail screen physically cannot render an installation button (`survey_request_detail_screen.dart:71-75`: `canCompleteSurvey` / `canReviewSurvey` / `canPlanRoute` all false when `actions = [authorizeOnu, completeInstallation]` → bottom shelf shows only Flag). **Correction to an earlier live read:** the backend DOES offer the action — `allowed_action: "complete_installation"`, `allowed_actions: ["authorize_onu", "complete_installation"]` — but those keys live at the TOP LEVEL of the detail envelope, not inside `data` (an earlier check read only `data` and wrongly reported them null). The backend needs no change. Ruled out as causes: null technician (`assigned_users.technician` is null, but no app code gates on it), the survey account's 403 on this request (team scoping as designed), D17 (the request was correctly created under "Cent-Tech Support").
- **Evidence:** Live detail for CRQ-20261125-N2ON1HQK (`6502031a-a826-404d-adb0-6eae69a5f1ce`, saved payload `/tmp/d_umair.json`): status `installation_assigned`, `team_flow` "Cent-Tech Support", `current_team` Centralized Tech (`functional_team_type: "survey"`, `functional_team_types: ["survey","installation","fiber_splicing","connection_verification","closing"]`), top-level `allowed_actions` as above, `stage_data.survey_feasibility_status: "feasible"`, `surveyed_at: 2026-11-25T11:08:07Z`. The list payload carries `status` but NO `allowed_actions` (verified in `/tmp/umair_list.json`), so card-tap routing keys on `status`, matching the backend's own status → allowed_action map (`survey_assigned → complete_survey`, `survey_review → review_survey`, `installation_assigned → complete_installation`, `splicing_assigned → complete_splicing`, `verification_assigned → complete_verification`, `closing_assigned → complete_closing`).
- **Fix (2026-11-25):** (1) **Stage-based routing** — new `Routes.detailRouteForRequest(request, fallbackRouteFor)` (`lib/core/router/app_router.dart`): `survey_assigned`/`survey_review` → survey detail, `installation_assigned` → installation detail, `splicing_assigned` → splicing detail, `verification_assigned` → verification detail, `closing_assigned` → closing detail, anything else → the session team's route (fallback, never a dead tap). Both card taps (`team_dashboard_screen.dart`, `paginated_request_list_screen.dart`) now push `Routes.detailRouteForRequest(request, detailRouteFor!)`. Placed on `Routes` (not `TeamModule`) to avoid a `team_module ↔ team_dashboard_screen` import cycle; `TeamModule.detailRouteFor` is untouched and remains the fallback. New status constants `surveyReview`, `verificationAssigned`, `closingAssigned` added to `ConnectionStatus` (`app_constants.dart`). (2) **Stage-aware guard** — `SessionTeamGuard` gains `stageAware: false` (default, strict single-team check unchanged). Detail routes pass `stageAware: true`: the guard then admits the user when the route's expected team is in the employee team's persisted `functional_team_types` list (`functionalTeamTypesProvider`, `dashboard_shell.dart`); when no list was ever stored (legacy sessions, or a backend that omits the field) it falls back to the strict single-team comparison, so old sessions behave exactly as before. Applied to the 5 detail routes AND the 4 ONU sub-routes (`oltList`, `waitingOnus`, `authorizeOnu`, `authorizeOnuSerial`) — those are reached from the installation detail's "Authorize ONU" button, so a user admitted to the detail screen must also reach them; list/dashboard routes and the survey action routes (`submitSurvey`, `reviewSurvey`, `surveyRoute`, `newRequest`) stay strict. (3) **Persist the list** — `Team` gains nullable `functionalTeamTypes` (`team.dart`, regenerated `team.freezed.dart`/`team.g.dart` via build_runner); `SecureStorage` stores it JSON-encoded under `employee.functional_team_types` (new key, added to `_employeeKeys`, written in `saveSession` + `updateEmployeeContext`, read by `getFunctionalTeamTypes()` — lenient: unparseable/missing → `null`); `AuthRepository` passes `team?.functionalTeamTypes` through on login and on the boot `GET /me` refresh. No backend change. No change to how `allowed_actions` are parsed. No change to D17 pre-select behaviour. No request/team/flow id is hardcoded anywhere. **Tests:** new `test/routing/stage_detail_routing_test.dart` (9: resolver table incl. unknown-status fallback, guard admits a multi-stage user / still bounces a single-stage user / legacy no-list fallback both ways, full-app tap as a survey-session multi-stage user — `installation_assigned` card opens the Installation detail with the Complete Installation CTA + Authorize ONU button for the exact live payload, survey-stage card still opens the Survey detail). **Phone check still needed:** as Umair, tap the `installation_assigned` request → Installation Detail with Complete Installation form + Authorize ONU button; complete installation → the next stage's form opens on the next tap; a survey-stage request still opens the Survey detail.
- **Build_runner note (2026-11-25):** a full unfiltered `build_runner build` ran clean (49 s, 21 outputs). Every file in `lib/models/` was re-verified byte-for-byte against the remote tip `3df83667` via blob-SHA comparison (all 57 files): the ONLY differences are the three intended `team.*` files — the other 11 rewritten files were byte-identical re-emissions. The regen dropped the D-batch hand-edit line in `connection_request.g.dart` AGAIN (`'item_requests': instance.itemRequests?.map((e) => e.toJson()).toList()` → plain `instance.itemRequests`); it was RESTORED verbatim, so the file is byte-identical to remote again (SHA `b353a708…`). It will be dropped again on every regen — re-apply after each `build_runner` run, or decide deliberately to drop it / add `explicitToJson: true`. **PC must run `flutter pub run build_runner build` and confirm identical regen for `team.*`; any diff beyond version/header noise must be reported, not committed — and re-apply the `connection_request.g.dart` line if the regen drops it again.**

---

## Verified passing (no defect)

- Scanner bounce fix holds (employee session seeded → scanner link reaches the form, back link works).
- Missing `account_type` → employee fallback; non-employee `account_type` refused with nothing saved; wrong-password / offline login.
- Scanner/employee session isolation both directions; scanner restore 401-clears / offline-keeps-identity.
- Sub-branch resolution (centralized / scoped / stale / empty).
- 10 MB guard incl. exactly-10 MB boundary, MIME rejection, draft survives failed submit, 201 success view.
- Plural/singular `allowed_actions` + authorize visibility incl. wrong status; Huawei/VSOL gating; discovery failure keeps cached list.
- Authorize shapes 1+2, gemport default 1, 3 s polling pending→running→succeeded with `ont_id`, failed-job retry, double-submit blocked, offline mid-poll, 5-min cap, 201-without-job-id.
- Token never logged (LogInterceptor headers off); ISP 360 branding on both login screens (grep-verified: no `Malik Fiber` / `malikfiber` on either login screen).

## Incidental observations (not counted as defects)

- Scanner login accepts a missing `account_type` (known judgement call — needs Haider's confirm; test pins the behaviour).
- PDF ID cards rejected by design per Haider, vs guide §4 listing PDF.
- `WaitingOnu` has no `error_message` field (failed rows show `authorization_reason` only).
- `LoginResponse.fromJson` throws a raw `TypeError` (not `ApiException`) when the backend omits `user.email` (`AuthUser.email` is required, unlike `Employee.email`) — malformed payloads surface as generic "Something went wrong".
- Survey detail allows route planning when `actions` is empty (`canPlanRoute = actions.isEmpty || canCompleteSurvey`).

## Could not test

- No live server, real OLT, or real credentials used. Whether `POST /login` returns `account_type` live, and any 404 on the new endpoints, remain unverified — **backend developer / Haider phone pass**.
- Installation-detail authorize visibility proven at model + rule level only, not by pumping the real detail screen (heavy map/provider harness); back-button-mid-poll proven at controller level, not widget level.
- One flake note: the scanner-link widget test once timed out under parallel load (pump budget) but passes in isolation and in the full-dir run.

---

## Scanning restoration assessment (2026-11-23)

**Status:** Scanner login restored (Phase A, plain session home, no scan UI). Real scanning is NOT restorable from surviving code alone — the old flow's wiring (providers, routes, list screen, network layer) never existed in any retrievable commit.

**Correction (Haider, 2026-11-23 ~16:29 PKT):** "Pehlay scanner login ho rha tha, matlab jo existing endpoints han us say hi scanner login karta tha." Scanner LOGIN used ONLY the existing endpoints (the same `POST /api/mobile/login` + `GET /me` that Phase A implements) — **scanner login is NOT gated on any backend documentation.** The open question is only the DEVICE-SCAN part (looking up / saving devices after login). The endpoint audit below was re-done against the surviving old code at main `173d911` (fetched 2026-11-23) and now separates "operation existed (surviving call site) but path undocumented" from "docstring-only, no surviving caller".

**Retrieval note:** the remote branch `backup/pre-midnight-ops-20261020` (commits f286dff / 581de6c) no longer resolves via the GitHub API — `get_file_contents` and `list_commits` both 404 on that ref, and the tool rejects raw SHAs. This assessment is therefore based on main `173d911`, verified byte-identical to remote main (`lib/models/device_scan.dart` blob SHA `80751980c3b5d62d5883944fcf37eefed3b4867f`). If the backup branch held a working `scanner_providers.dart`, it is unrecoverable from the remote now.

### 1. What the old flow did end-to-end (from surviving code only)

Entry: staff login had a "Device scanner? Sign in here" link to `Routes.scannerLogin` — **that route never existed at HEAD, so the link was dead**. Scanner login (email + password) was supposed to POST to a scanner-only endpoint and restore silently via `GET /me`, then go to `Routes.scannerHome` — **that route also never existed, and there was never a scanner home screen**. After login the flow was supposed to show an **untracked-devices list** (devices with `status == 'untracked'`) — **no such screen, route, or provider ever existed in the repo**. Tapping a row opened `AddDeviceDetailsScreen` (route `extra` = `ScannedDevice`); it was scan-only by product rule (no text fields): "Scan serial + MAC" opened one camera session (`DeviceScanBothDialog`) classifying each code on the spot — MAC-like fills the MAC slot, serial-like fills the serial slot, both filled auto-closes; or "Scan Serial" / "Scan MAC" opened `DeviceScanDialog` for one code. Scanned MACs were normalized to canonical `AA:BB:CC:DD:EE:FF` (`normalizeMacAddress`, handles `MAC:` prefixes, dash/colon/bare-12-hex forms). Save was enabled once ≥1 identifier was present and sent **only changed fields** (never `status`, never `""`); on success the server message was shown verbatim, the untracked list was invalidated, and the screen popped. Error handling: save 403/404 → drop the stale row, refresh, pop; save 422 duplicate (`"already been taken"` + mac/serial wording match) → inline error plus a "Show existing device" action that ran a lookup and showed the existing device in a dialog. The camera dialogs were also *described* as used from the complete-installation form to capture the ONU/ONT MAC — **no such caller exists at HEAD** (`complete_installation_screen.dart` contains no scan call); their only surviving caller was `AddDeviceDetailsScreen`.

**What actually survived as real, working code:** the two camera dialogs (`DeviceScanDialog`, `DeviceScanBothDialog`), the classifiers/normalizers (`isMacAddress`, `normalizeMacAddress`, `isSerialNumber`, `ScannedIdentifiers`), the save helpers (`changedDeviceFields` with MAC-separator-insensitive comparison, `hasIdentifier`), and the lenient models in `lib/models/device_scan.dart`. **What did not survive (or never existed):** everything that would have made it run — `scanner_providers.dart` (imported by both old screens, zero hits in `git log --all`), the scanner network/repository (`restoreSession`, `login`, `updateDevice(id, body)`, `lookup(code)`, `untrackedDevicesProvider`), the scanner routes, the scanner home, and the untracked list.

**Headline:** Haider's "it worked before the redesign" cannot be confirmed from any surviving code — either it worked from a PC-only state that was never pushed (possibly the now-deleted backup branch), or from an earlier build. This does not disprove his memory; it means no surviving code proves the flow end-to-end.

### 2. Endpoint table (base `https://184-164-137-101.sslip.io/api/mobile`)

Every path below comes from a docstring comment or a method name in the surviving code — **no HTTP call site for any device-scan endpoint survives**, so method + path + payload are as-claimed, not as-verified. Nothing here is in the ISPFINAL guide or in `Endpoints` (which has no device-scan paths at all).

| # | Method + path (as claimed) | Payload / response (as written in old code) | Confidence |
|---|---|---|---|
| 1 | `POST /login` (unified; docstring also names `POST /device-scan/login`) | Req: `{email, password}` (+ device_name). Resp: `{message, account_type, token, expires_at, account: {id, name, email, phone, is_active, organization_id, company_id, branch_id, sub_branch_id, warehouse_id}, warehouses: [{id, name, location}]}`; `account_type == 'scanner'` selects the scanner branch | **RESOLVED (Haider, 2026-11-23): scanner login used the existing endpoints — the unified `POST /login` is the endpoint. The `POST /device-scan/login` alternative is docstring-only and NOT needed. Already implemented in Phase A.** |
| 2 | `GET /me` | Resp: session/account (shape not specified in old code) | MEDIUM — restore pattern matches new code, but old response parsing is lost with the providers file. |
| 3 | `GET /devices` | Resp: `{devices: [{id, device_code, serial_number, mac_address, status, condition, notes, item: {id, name, sku}, warehouse: {id, name, location}, customer: {name}, assigned_at}], count}`; "capped server-side (no pagination)" | **UNKNOWN — docstring-only.** No surviving caller at all (the `untrackedDevicesProvider` the screens invalidate is itself lost). Whether the list endpoint exists, and whether it filters server-side or client-side, is unverified. |
| 4 | `GET /items` | Resp: items `[{id, name, sku}]`; "picker is populated ONLY from this call — ids are never invented" | **UNKNOWN — docstring-only.** No picker UI exists in any surviving screen, so no surviving caller; possibly belonged to a register flow that was never built. |
| 5 | `GET …/lookup?code=` (prefix missing in the docstring) | Req: `code` = serial or MAC. Resp: `{found, code, message, device}`; a MISS is still HTTP 200 — callers must branch on `found`, never the status code | **EXISTED but path undocumented.** The call site survives (`AddDeviceDetailsScreen` calls `scannerRepositoryProvider.lookup(code)`), so the operation existed on the backend — but the repository implementation is lost, so the full path is unknown (presumably `/device-scan/lookup?code=`, unverified). |
| 6 | `PUT /devices/{id}` (inferred; model comment says "the PUT/POST body", "register (201) and update (200)") | Req: **only changed fields** from `{serial_number, mac_address, device_code, condition, notes}`; `status` never sent; `""` never sent; MAC separator-only changes not sent. Resp: `{message, device}` (201 register / 200 update); message worded for verbatim display | **EXISTED but path/method undocumented.** The call site survives (`AddDeviceDetailsScreen._save()` calls `scannerRepositoryProvider.updateDevice(id, body)`), so the update operation existed — but the repository implementation is lost, so `PUT /devices/{id}` is the natural reading, not a verified fact. No register (`POST`) call site survives anywhere. |

Also note an internal contradiction in the old code: the `device_scan.dart` header says "scanned values are stored as-given (trimmed only) — no case conversion, no MAC reformatting", but `AddDeviceDetailsScreen._scan()` actually calls `normalizeMacAddress()` and the `173d911` commit message records a "scanner save bug fix (MAC format normalize…)". The screen's behavior (normalize to `AA:BB:CC:DD:EE:FF`) is what ran; the docstring rule is stale.

### 3. Porting plan (onto the new theme tokens + new scanner session)

**Dependencies — one addition, no other new deps.**
- `mobile_scanner: ^7.5.0` (latest on pub.dev, 2026-11-01). Verified floor: 7.x requires Flutter ≥ 3.29.0 (7.0.0 changelog), satisfied by Flutter 3.35.2 / Dart 3.9.0 and by the app's `sdk: ^3.9.2`. **Not verified:** the exact Dart SDK range of 7.5.0 from a primary source — `flutter pub get` on the PC must confirm resolution; fallback pin `^7.2.0` / `^7.3.0` if it fails. Old dialog code uses `MobileScannerController(formats: …)`, `MobileScanner(controller:, onDetect:, errorBuilder:)`, `BarcodeCapture` / `barcode.rawValue` — all still current in the 7.x API docs, so no API migration is expected.
- Android: add `<uses-permission android:name="android.permission.CAMERA"/>` to `android/app/src/main/AndroidManifest.xml` (currently only `RECORD_AUDIO` + `ACCESS_FINE_LOCATION` are declared). No Gradle change: Flutter 3.35 defaults are minSdk 24 (≥ mobile_scanner 7.x's 23) and compileSdk 35 (≥ 34). iOS: `NSCameraUsageDescription` already present in `ios/Runner/Info.plist`. No `permission_handler` needed — denial is already handled by the dialogs' `errorBuilder` ("Camera unavailable. Type the MAC address manually instead.").
- The new scanner session is reused as-is: `POST /login` + `account_type` gate, `scanner.*` token keys, `GET /me` restore, `scannerSessionProvider`. (Haider confirmed 2026-11-23: scanner login used the existing endpoints — do NOT add a separate `POST /device-scan/login`.)

**Reusable verbatim (pure Dart, zero theme deps):** `isMacAddress`, `normalizeMacAddress`, `isSerialNumber`, `ScannedIdentifiers`, `changedDeviceFields` (+ `_sameMacHex`), `hasIdentifier`, and the models `ScannedDevice`, `DeviceItem`, `LookupResult`, `DeviceSaveResult`, `DevicesPage`, `ScannerWarehouse`, `ScannerAccount`. (`ScannerLogin` is superseded by the new freezed `LoginResponse` — its only unique field is `warehouses`, which no surviving UI ever used.)

**Must be written fresh (never existed):** `lib/features/device_scan/data/scanner_network.dart` — extend the existing `ScannerNetwork` seam with `lookup`, `getDevices`, `updateDevice` (and `registerDevice` only if the backend documents it); `ScannerRepository` methods for the same; `scanner_providers.dart` — rewrite fresh in the new §0 pattern (`ScannerAuthController` already exists; add `untrackedDevicesProvider` + an add-details controller); the **untracked-devices list screen** (new — list from `GET /devices`, filter `untracked`, tap → details); **scanner home** (extend the current plain session screen: account card + untracked list or a "Scan devices" entry — do not keep it as a dead-end screen).

**Must be rewritten (exists, but on deleted theme/primitives):** `DeviceScanDialog` + `DeviceScanBothDialog` — re-theme only (hardcoded black fullscreen, `BorderRadius.zero`, white bottom card, `IBM Plex Mono` slot values → `FieldOpsDesignTokens` + theme `colorScheme`; keep the classification logic untouched). `AddDeviceDetailsScreen` — re-theme + rewire: it imports deleted `field_ops_colors.dart` and deleted `FieldOpsCard`; `BrandedHeader`, `SectionCard`, `StatusBadge`, `InfoRow` survive in the new tree (modified — re-check their APIs at port time). Keep its scan-only product rule (no text fields), its `scanHandler` test seam, and its 403/404 + 422-duplicate handling.

**Files to write / rewrite (summary):** write — `scanner_network.dart` (extend), `scanner_repository.dart` (extend), `scanner_providers.dart` (fresh), untracked-list screen (new), `lib/models/device_scan.dart` (restore, minus `ScannerLogin`); rewrite — `device_scan_screen.dart` dialogs (re-theme), `add_device_details_screen.dart` (re-theme + rewire), `scanner_home_screen.dart` (extend), `pubspec.yaml` (+ `mobile_scanner`), `AndroidManifest.xml` (+ CAMERA), `app_router.dart` (+ list/details routes), `Endpoints` (+ device-scan paths once documented). Tests: model `fromJson` tests from real backend payloads, `changedDeviceFields` unit tests (incl. MAC-separator no-op), classifier tests (`isMacAddress`/`isSerialNumber` incl. bare-12-hex-is-MAC rule), repository tests with a fake network, token-separation tests (scanner vs employee).

**Effort estimate (app-side only, after backend docs exist):**
- Phase 1 — deps + permissions + re-themed dialogs + restored pure helpers/models: **S (~½ day)**.
- Phase 2 — network/repository/providers + endpoint constants + model tests: **S (~½ day)**.
- Phase 3 — untracked list + scanner home + re-themed add-details + routing: **M (~1–1.5 days)**.
- Phase 4 — tests + phone verification against the real server (login as scanner, scan a real ONU label, save, duplicate path, 403/404 path): **M (~1 day + Haider's phone rounds)**.
- Total app-side **~3–4 days** of focused work. **Gating, not counted above:** backend confirmation of the device-scan operations only — the exact paths for `lookup`, `updateDevice`, `GET /devices`, `GET /items` (owner: the backend developer — Haider works on app only). Scanner login is NOT gated (existing `POST /login`, Haider-confirmed). Without the device-scan paths the port would be guessing, which is how the old flow ended up with a docstring/backend mismatch already.

### 4. Genuinely unknown (do not guess these)

1. **The backup branch is gone** — whether f286dff / 581de6c contained a working `scanner_providers.dart`, routes, or list screen cannot be verified anywhere now.
2. **Login endpoint — RESOLVED (Haider, 2026-11-23):** scanner login used the existing endpoints — unified `POST /login` (+ `GET /me` restore), already implemented in Phase A. The `POST /device-scan/login` alternative in the old model docstring is not needed and must not be built. The only backend question left is the device-scan operations (rows 3–6 above).
3. **Every device-scan path/method**: no HTTP call site survives; `GET /devices`, `GET /items`, `…/lookup?code=`, `PUT /devices/{id}` are docstring/method-name inferences. The `/device-scan/` prefix itself is assumed — the model header says "`/device-scan/…` on the main host", which could equally be under `/api/mobile` or at host root.
4. **Whether `GET /devices` is filtered server-side** (query param?) or client-side (`isUntracked`), and what "capped server-side" caps at.
5. **Whether `GET /items` was ever called by any UI** (no picker survives) and whether a register (`POST`) flow existed at all.
6. **What `warehouses` in the old login response was for** — no surviving screen used it; possibly a warehouse picker that was never built.
7. **Duplicate-error wording contract**: the 422 handling string-matches `"already been taken"` + `mac`/`serial` in the backend message — exact backend wording unverified against the live server.
8. **mobile_scanner 7.5.0's exact Dart SDK range** — resolution must be proven by `flutter pub get` on the PC.
9. **Whether scanning ever worked end-to-end on a phone from this codebase** — no surviving code could compile the flow (missing providers + routes + `mobile_scanner`), so Haider's pre-redesign working state, if real, came from a build whose source is not in any retrievable commit.

## D19 — BLOCKER + MAJOR — FIXED 2026-11-26 (NOT pushed) — ISPFinal Mobile API Developer Guide Rev 1.0 (26 Nov 2026): base URL, installed-device MAC, authorize cap, new survey statuses, PPPoE/inventory blocks, profiles endpoint, voice-note POST, document download

Haider (2026-11-26 16:05 PKT): implement per the new guide, be careful nothing breaks, check the doc first for problems, the base URL change is in it, test all the APIs, ask before building the app. Implementation done in lib/ + test/ on 2026-11-26; **NOT pushed** — needs Haider's "Han, push kar do", and the app build needs his explicit go-ahead ("app bananay say pehlay puch lena").

Live context (Luna, 2026-11-26, new base, Umair account): login/me/dashboard/create-data/list/detail/sub-branches/inventory-items (47)/direct-olts/profiles (8 line, 3 service, 113 VLAN)/waiting-onus/documents-download/notifications/logout — all HTTP 200. Discover-waiting-onus is POST, not GET (doc says GET; live GET → 405 "Supported methods: POST"). POST writes were NOT executed live — no write is claimed live-verified. Old base sslip.io still alive.

### D19.1 — Base URL swap

`lib/core/constants/app_constants.dart:14` — `'https://184-164-137-101.sslip.io/api/mobile'` → `'https://ttsn.onlinecer.com/api/mobile'`. Only code place (grep: 0 sslip.io hits left in lib/ + test/). The `--dart-define=API_BASE_URL` override still works (unchanged code path).

### D19.2 — BLOCKER — `installed_device_mac` on complete-installation (guide §9)

The app sent ownership + FAT id but NEVER `installed_device_mac` (only trace was `lib/core/network/api_exceptions.dart` error handling) — installation would 422 on the new server.

- New `lib/shared/validation/mac_address.dart`: `normalizeMacAddress()` (colon/dash/dot/bare-12-hex + optional `MAC:` prefix → canonical uppercase `AA:BB:CC:DD:EE:FF`, null when invalid), `isMacAddress()`, `validateMacAddress()` (missing → 'Enter the installed device MAC address.'; invalid → 'Enter a valid MAC address (e.g. AA:BB:CC:DD:EE:FF).'). No MAC classifier existed in lib/ (the old device-scan helpers are gone) — written fresh.
- `lib/features/installation/data/complete_installation_network.dart`: both `completeInstallationJson` and `completeInstallationMultipart` (interface + `DioCompleteInstallationNetwork`) gained `required String installedDeviceMac` + `String? installedDeviceSerial`; JSON sends `installed_device_mac` always, `installed_device_serial` only when non-empty; multipart sends both as form fields (mirrors the D16 `items` two-path pattern).
- `lib/features/installation/data/complete_installation_repository.dart`: `submit()` gained the same two params, passed through to both network paths.
- `lib/features/installation/presentation/installation_providers.dart`: `CompleteInstallationController.submit()` gained the two params. Also gained the `voiceNoteWarning` state field (D19.7).
- `lib/features/installation/presentation/complete_installation_screen.dart`: "Installed device" section after the FAT node section (before wire): required "Device MAC address" TextFormField (`textCapitalization: characters`, hint `AA:BB:CC:DD:EE:FF`, `validator: validateMacAddress`) + optional "Device serial (optional)" TextFormField (`maxLength: 150`). Submit normalises the MAC and blocks when `mac == null` (defensive; the form validator already blocks). FAT-node dropdown, ownership, photos, items, coordinates untouched. Progress checklist unchanged (still 3 items: ownership/FAT/DP).
- Tests: `test/installation/complete_installation_network_test.dart` (MAC on both paths, serial forwarding), `test/installation/complete_installation_repository_test.dart` (9 calls updated + serial assertions), `test/installation/merged_screen_test.dart` (form-level: empty MAC → error + 0 calls; invalid MAC → error + 0 calls; `aabbccddeeff` + serial `FHTT-22A25980` → 1 JSON call, `lastMac == 'AA:BB:CC:DD:EE:FF'`, `lastSerial == 'FHTT-22A25980'`), `test/shared/mac_address_test.dart` (12 tests).

### D19.3 — Authorize description 64-char cap (guide §16)

`lib/features/onu/presentation/authorize_onu_screen.dart`: new top-level `validateAuthorizeDescription()` (required; >64 chars → 'Description must be 64 characters or fewer.' — flags a pre-filled customer name longer than 64 instead of letting the POST 422); description TextFormField gained `maxLength: 64` + `helperText: 'Max 64 characters'` + `validator: validateAuthorizeDescription`. Profile/VLAN/gemport behaviour untouched here. Tests: `test/onu/authorize_description_test.dart` (validator + dropdown-item helpers).

### D19.4 — `inventory_pending` / `survey_not_feasible` / `survey_completed` statuses + routing (guide §8)

Feasible survey + items → `inventory_pending` (then `installation_assigned` after web approval, or `survey_review` if no installation team); not-feasible → `survey_not_feasible` (reason required — already enforced); feasible + no items → `survey_completed`. Previously `inventory_pending` appeared only in comments and fell back to the session-team detail route.

- `ConnectionStatus` (`lib/core/constants/app_constants.dart:99-113`) gained `inventoryPending`, `surveyNotFeasible`, `surveyCompleted` with a §8 lifecycle comment.
- `Routes.detailRouteForRequest` (`lib/core/router/app_router.dart`) maps all three → `surveyDetailFor`. Existing D18 entries unchanged.
- `lib/features/survey/presentation/survey_request_detail_screen.dart`: `canPlanRoute` changed from `detail.actions.isEmpty || canCompleteSurvey` to `canCompleteSurvey || canReviewSurvey` — a read-only detail (empty `allowed_actions`, e.g. `inventory_pending`) now shows NO actionable buttons (Plan Route was the one that leaked; Complete Survey / Review were already gated). This matches the pre-existing "Incidental observations" note that flagged this exact behaviour. No new buttons invented; inventory approval is web-only.
- Tests: `test/routing/stage_detail_routing_test.dart` (resolver-table case for the three statuses), `test/survey/detail_bottom_shelf_test.dart` (inventory_pending detail with no allowed actions shows no Plan Route / Complete Survey / Review; screen still renders read-only).

### D19.5 — Parse `pppoe_credentials` + `installation_inventory` in detail (guide §6)

Detail returns `pppoe_credentials {available, username, password, password_visible}` and `installation_inventory {warehouse, assigned_items, available_items, request_status, can_request, request_endpoint}`. Neither was parsed before.

- `ConnectionRequest` (`lib/models/connection_request.dart:59-87`) gained nullable `pppoeCredentials` + `installationInventory` (`Map<String, Object?>?`, display-only) via a new `_LenientMapConverter` (missing/null/non-object → null, never throws — a plain freezed `Map` field would throw on a non-map value).
- `TeamStageDetail` (`lib/features/stage_shared/models/team_stage_detail.dart`) gained the same two fields as `Map<String, dynamic>?`, parsed leniently in `fromJson`.
- New shared cards `lib/shared/widgets/pppoe_inventory_cards.dart`: `PppoeCredentialsCard` (renders nothing when null; password shown only when `password_visible == true`, else `••••••••`; `available == false` → "Credentials not generated yet.") and `InstallationInventoryCard` (request_status / can_request Yes-No / warehouse name / assigned + available item counts; renders nothing when the block is null or empty; `request_endpoint` deliberately NOT rendered — it is a web action).
- Wired into: survey detail screen (after Assignment card), installation detail Overview section (after Locations), `TeamStageDetailSections` (after documents).
- **Known gap:** the splicing detail uses its own `SplicingDetail` model (no documents/PPPoE parsing) — NOT covered.
- Tests: `test/models/connection_request_detail_blocks_test.dart` (live shapes for both models; absent/null/non-object/partial all parse safely).
- **build_runner note:** full `flutter pub run build_runner build` ran clean (47s, "wrote 6 outputs", the `ConnectionRequest` change). As always, the regen dropped the hand-edit line in `lib/models/connection_request.g.dart` — restored verbatim (now line 68: `'item_requests': instance.itemRequests?.map((e) => e.toJson()).toList(),`). **PC must run `flutter pub run build_runner build` and re-apply that line if dropped, then confirm identical regen.** `lib/models/` verified byte-for-byte against remote tip `8f9e457b` via blob-SHA comparison: the ONLY differences are the three `connection_request.*` files (new fields) plus the new `lib/models/olt_profiles.dart`; every other model file is identical to remote.

### D19.6 — Wire §15 profiles endpoint (guide §15)

`GET /lookups/direct-olts/{olt}/profiles?sub_branch_id=` returns `{olt, line_profiles[{value,label,huawei_profile_id}], service_profiles[{...}], vlans[{value,vlan_id,name,label}], authorization_preset{ready,gemport}}`. Live shape: 8 line / 3 service / 113 VLANs.

- `Endpoints.oltProfiles(oltId, {subBranchId})` (`lib/core/constants/app_constants.dart`) — path `/lookups/direct-olts/{olt}/profiles` + `?sub_branch_id=` when given.
- New hand-written lenient model `lib/models/olt_profiles.dart` (NO codegen, like TeamStageDetail): `OltProfiles {olt, lineProfiles, serviceProfiles, vlans, authorizationPreset}` with `OltProfileOption {value, label, huaweiProfileId}` and `OltVlanOption {value: int, label, vlanId, name}`; defensive `data`-envelope unwrap; string-encoded VLAN values accepted; entries without a usable value dropped.
- `OltNetwork.fetchProfiles` + `DioOltNetwork` (`lib/features/onu/data/olt_network.dart`), `OltRepository.fetchProfiles` (`lib/features/onu/data/olt_repository.dart`), `oltProfilesProvider = FutureProvider.family<OltProfiles, String>` keyed by OLT id reading scope from `subBranchStateProvider` (mirrors `waitingOnusProvider`) (`lib/features/onu/presentation/olt_providers.dart`).
- Authorize screen (`lib/features/onu/presentation/authorize_onu_screen.dart`): `_AuthorizeBody` watches `oltProfilesProvider(olt.id)`; line/service profile + VLAN + user-VLAN fields become `DropdownButtonFormField`s fed by the profiles response when loaded with options, otherwise today's free-text fields (loading/error/empty all fall back — authorize never breaks if the endpoint is unavailable). Controllers stay the single source of truth (dropdowns read/write the same `TextEditingController`s, submit/payload code 100% unchanged; both VLAN dropdowns use the same `vlans` array with independent selections; `value` for payload, `label` for display). Top-level pure helpers `profileDropdownItems()` / `vlanDropdownItems()` append the current value as an extra item when it is not in the list (a preset value not returned by the endpoint can never crash the dropdown — a DropdownButtonFormField value must match an item). Preset-ready still pre-fills from the preset as today; preset-not-ready dropdowns are required with the same error messages as the text fields. GEM port stays a text field. Dropdowns use `initialValue:` (not deprecated `value:` — verified against the SDK: `DropdownButtonFormFieldState.didUpdateWidget` calls `setValue(widget.initialValue)` when it changes, so behaviour is identical).
- Tests: `test/onu/olt_profiles_test.dart` (8/3/113 parse + repository fetch with/without scope), `test/onu/authorize_description_test.dart` (dropdown-item helpers). Existing test fakes implementing `OltNetwork` (`test/onu/olt_repository_test.dart`, `test/ispfinal_adversarial/adversarial_detail_olt_test.dart`) gained a `fetchProfiles` stub.

### D19.7 — Wire §20 voice-note POST as the reliable voice path (guide §20)

`POST /connection-requests/{request}/voice-note`, multipart `voice_note` (required, max 10 MB), HTTP 201. The doc warns "do not assume stage completion saves a voice note" — the app only sent `voice_note` inside stage completion. Design (least invasive, stage completion never breaks): after a stage completion succeeds, if a voice recording was captured for that stage, upload it via the standalone endpoint as a best-effort follow-up — errors are shown to the user but NEVER fail or roll back the completed stage, and NEVER double-send on retry (upload once per recording). `voice_note` is STILL sent inside stage completion as today (not removed).

- New `lib/features/voice_notes/data/voice_note_network.dart`: `VoiceNoteNetwork` interface + `DioVoiceNoteNetwork` — `POST Endpoints.requestVoiceNote(requestId)` (`/connection-requests/{id}/voice-note`), multipart `voice_note` via the authenticated `ApiClient`.
- New `lib/features/voice_notes/data/voice_note_repository.dart`: `VoiceNoteRepository.uploadBestEffort({requestId, voiceNotePath, voiceNoteMimeType})` → `Future<String?>` (null = uploaded or nothing to do; non-null = user-facing warning). NEVER throws. Validates size (10 MB) + MIME (reuses `allowedVoiceNoteMimeTypes`/`maxVoiceNoteBytes`); upload-once rule via in-memory `Set<String> _attempted` keyed `'$requestId|$path'`, marked BEFORE the upload starts so a retry can never double-send (a failed first attempt is also marked — no re-send ever; deliberate trade-off, noted here).
- New `lib/features/voice_notes/presentation/voice_note_providers.dart`: `voiceNoteNetworkProvider` + `voiceNoteRepositoryProvider` (one instance per container, so the once-set lives for the app session).
- Wired into all four stage completions, awaited after a successful submit, failure only warns: `SubmitSurveyController` (+ `voiceNoteWarning` field on `SubmitSurveyState`), `CompleteInstallationController` (+ field on `CompleteInstallationState`), `CompleteSplicingController` (+ field on `CompleteSplicingState`), `TeamStageCompletionForm._submit` (verification/closing shared form — warning appended to the success snackbar message). Screens surface the warning: submit-survey screen reads the warning and shows it via `_snack` after the success overlay pops, before `context.go` (root ScaffoldMessenger keeps it visible across navigation); installation form + splicing screen append `'\n$warning'` to the success snackbar text.
- Tests: `test/voice_notes/voice_note_repository_test.dart` (9 tests: upload once, no-op without a recording, never re-sent incl. after failure, failure returns a warning and never throws, oversize/unsupported-MIME rejected without a network call, missing file warns, MIME derived from extension). **Not tested:** the controller wiring (one controller-level test asserting `state.voiceNoteWarning` is set on follow-up failure while the result is still returned) — the repository is the unit under test; the wiring is a two-line call site in each controller.
- **Known trade-off:** a failed first attempt is never retried (marked attempted before sending). If the backend later needs a retry path, the once-set must become per-recording-state instead of a plain set.

### D19.8 — Wire §21 document download (guide §21)

Detail returns documents as URLs (`id_card_front_url`, `id_card_back_url`, `utility_bill_url`, `connection_form_url` — live-verified on the new base). The detail screen rendered documents as plain ListTiles with no onTap (`team_stage_detail_sections.dart:106-112`).

- `ApiClient.downloadBytes(url)` (`lib/core/network/api_client.dart`) — `_guard`-wrapped (auth + typed errors + 401 handling), `ResponseType.bytes`, absolute URL used as-is / relative resolved against baseUrl, returns `List<int>`.
- New `lib/features/stage_shared/data/document_download.dart`: `DocumentDownloader` (fetch via authenticated client; save to app temp dir via `path_provider` — never a public cache; open with `url_launcher` `Uri.file(path)`, `LaunchMode.externalApplication`; `fetchBytes` kept separate so tests can assert the auth header without touching the filesystem; `download()` throws `DocumentDownloadException` on missing URL/download failure; file that downloads but cannot be opened returns `opened: false` with the saved path — never an exception).
- New `lib/features/stage_shared/presentation/document_download_providers.dart`: `documentDownloaderProvider`.
- `TeamStageDetailSections._documents` rows are now tappable `_DocumentRow` (ConsumerStatefulWidget): spinner + tap-ignored while downloading, error snackbar on failure (never crashes the detail screen), "Saved to <path> — no app could open it." when the viewer can't open it, "Document downloaded." on success.
- **Limitation:** `url_launcher` was already a dependency; no `open_file`/`share_plus` exists in pubspec — there is no in-app viewer; opening relies on the system viewer, falling back to showing the saved path. Documents appear only in `TeamStageDetailSections` (verification/closing detail screens); survey/installation/splicing detail screens render no documents section (out of the stated scope).
- Tests: `test/stage_shared/document_download_test.dart` (bearer header asserted on the download request; no-token case sends no Authorization header; widget test taps a document row and asserts the provider downloader was called with the exact URL).

### D19 — verification (2026-11-26, VM)

- `flutter analyze lib` — **0 issues**.
- Full suite — **448 pass / 1 fail** (baseline 393 pass / 1 fail; **+55 new tests, all passing**). The 1 fail is the pre-existing `test/installation/complete_installation_flow_test.dart` compile failure (imports nonexistent `RequestDetailScreen`; out of scope, not fixed).
- New test files: `test/shared/mac_address_test.dart` (12), `test/onu/authorize_description_test.dart` (10), `test/onu/olt_profiles_test.dart` (7), `test/models/connection_request_detail_blocks_test.dart` (8), `test/voice_notes/voice_note_repository_test.dart` (9), `test/stage_shared/document_download_test.dart` (4). Extended: `test/installation/merged_screen_test.dart` (+1 MAC widget test), `test/installation/complete_installation_network_test.dart` + `test/installation/complete_installation_repository_test.dart` (MAC params), `test/routing/stage_detail_routing_test.dart` (+1 resolver case), `test/survey/detail_bottom_shelf_test.dart` (+1 read-only case).
- pubspec.yaml / pubspec.lock / android/ untouched (no package added — `url_launcher` and `path_provider` were already dependencies).

### D19 — NOT implemented / NOT verified (exact reasons)

1. **No live POST write was executed** (per instruction): complete-installation with a MAC, authorize with a dropdown-picked profile, and the voice-note follow-up upload are unit/widget-tested only — the 422 fix, installed-device persistence, and the follow-up upload's server acceptance are unverified until a phone test on the new base.
2. **Controller-level voice-note wiring test** (one test asserting `state.voiceNoteWarning` on follow-up failure) was not written — repository covered; wiring is a two-line call site per controller.
3. **Splicing detail PPPoE/inventory display** — `SplicingDetail` has no such parsing; out of scope, noted as a known gap above.
4. **Document in-app viewer** — no viewer package exists in pubspec; opening relies on the system viewer via `url_launcher` with a saved-path fallback (see D19.8 limitation).
5. **Survey-account `team_flows: []`** (D17 open item) — unchanged by D19; still a backend config question, not an app bug.
6. **Discover-waiting-onus method mismatch** — doc says GET, live is POST (GET → 405). The app already uses POST (`OltNetwork.discoverWaitingOnus`); no app change needed, but the guide text is wrong on this point.

### D19 — phone checks (for Haider, after push + build)

1. Complete a real installation with a MAC on the new base — confirm no 422 and the installed device persists server-side (check the detail afterwards shows the device / installed-device fields).
2. Authorize with a dropdown-picked profile (line + service + VLAN + user VLAN) — confirm the authorize succeeds and the preset pre-fill still works when ready.
3. An `inventory_pending` request opens the survey detail read-only (no Plan Route / Complete Survey / Review buttons).
4. A feasible survey generates PPPoE credentials — confirm the detail shows the username/password card (password masked unless `password_visible`).
5. Record a voice note on a stage completion — confirm the stage still succeeds even if the follow-up upload fails (e.g. offline), and the warning appears without blocking.
6. Tap a document row on a verification/closing detail — confirm it downloads and opens (or shows the saved path if no viewer can open it).
7. Login on the new base (`ttsn.onlinecer.com`) works as before; the old sslip.io base is no longer used by the app.

## D20 — Dashboard redesign — IMPLEMENTED + VERIFIED 2026-11-27 (NOT pushed) — 5-tile dashboard replaces the greeting hero / stats / Recent Requests

Haider's request (2026-11-27, 3 screenshots): the first 2 are the current Survey dashboard (blue greeting hero "Good morning, Umair Shafique", GPS strip, Pending/Completed/Total stats, My Tickets card, Recent Requests with the "CRQ-20..." truncation, "+ New request"); the 3rd is the reference design to copy. Direction approved by Haider 2026-11-27 08:11 PKT with ONE change — **remove the Recent Requests section only**, rest as previewed. Size correction from Haider 2026-11-27 08:21 PKT — all 5 tiles COMPACT (see the size spec below). **NOT pushed** — push needs fresh approval after verification.

### D20 — what the dashboard is now

- Compact header: employee name (bold) + team name (muted) on the left; settings gear icon + logout icon (red-tinted circle) on the right. Header stays **full width**.
- 5 tiles, each a card with a tinted icon chip left, title, big coloured number + small label right, chevron: Connection Flow (blue), My Tickets (green), Inventory Items (purple), Waiting ONUs (amber/orange), ONU Authorization (red).
- "+ New request" full-width primary button at the bottom (sky `#5BC0DE` fill with dark-navy ink `#0B132B`, never white on sky). Button stays **full width**.
- **Gone:** greeting hero + GPS strip, Pending/Completed/Total stats row, My Tickets card, Recent Requests section, View All button. (The greeting hero's `PulseDot` is gone from the dashboard; `PulseDot` itself still exists in `ops_widgets.dart` for other uses.)

### D20 — size spec (Haider, 2026-11-27 08:21 PKT)

- Tiles are **85% of the screen width, centered** (equal margins both sides) — `Center` + `FractionallySizedBox(widthFactor: 0.85)`.
- Tiles are **~60% of the preview tile height, ~47px tall**: icon chip 32×32 (radius 10, icon size 20), title 14px (`labelLg`, w700), number 20px (`dataLg`, height 1.0), label 11px (`labelSm`, w500), number–label gap 2, vertical card padding 7px, horizontal 12px, tile gap **10px** (header gap 16 and button top padding 16 unchanged).
- Header and the "+ New request" button stay full width.
- Widget test proves it: tile width closeTo 652.8 (= 85% of 768 = 800 viewport − 32 ListView padding), left offset closeTo 73.6, height >40 and <52, icon size property 20, title fontSize 14, number fontSize 20. (Note: asserting the rendered Icon's measured width gives 32.0 — the parent chip box — so the test asserts the Icon widget's `size` property instead; the 32px chip is proven by the 47px tile height.)

### D20 — tile data sources (live numbers, Umair, 2026-11-27 morning, new base)

All counts reuse existing providers/repositories — no new endpoints invented. Loading state shows a placeholder dash (`–`); error state shows 0. A failed count never crashes the dashboard or blocks the other tiles.

- **Connection Flow** — `team_flows.length` from `GET /connection-requests/create-data` (live: 2 — Installation, Cent-Tech Support). Label "Available". Provider: `dashboardTeamFlowCountProvider` (`createDataProvider`, scope from `subBranchStateProvider`, `canProceed ? effectiveId : null`).
- **My Tickets** — open tickets from `GET /tickets` (live: 0). Label "Open". Provider: `dashboardOpenTicketCountProvider` (`ticketPageProvider` with `TicketQuery(status: 'OPEN')`, page 1, `meta.total ?? data.length`). **Counts status OPEN only** — `IN_PROGRESS` / `WAITING_CUSTOMER` are NOT included; there is no backend open-aggregate on GET /tickets.
- **Inventory Items** — `GET /lookups/inventory-items` rows (live: 47). Label "Total". Provider: `dashboardInventoryCountProvider` (inventory rows length).
- **Waiting ONUs** — waiting ONUs across the user's OLTs via existing direct-olts + waiting-onus providers (live: 0 on Wah OLT). Label "Waiting". Provider: `dashboardWaitingOnuCountProvider` (direct OLTs, then waiting-onus per OLT, summed; per-OLT try/catch contributes 0 on failure).
- **ONU Authorization** — **DERIVED**: number of connection requests with status `installation_assigned` from the existing list provider (live: 1). Label "Pending". Provider: `dashboardPendingAuthorizationProvider` (`installationRequestsProvider(1)`, `meta.total`; also the navigation source for the first pending request). **There is NO backend endpoint for a true pending-jobs count** — a short code comment on the provider says so, and it is recorded here. A backend endpoint would be needed for a true count.

### D20 — navigation + how the request list stays reachable

Each tile opens the matching existing screen/route where one exists; where none exists it opens the closest existing screen (gap listed).

- Connection Flow → New Request flow step when the team can create requests (`showNewRequest`, survey only); otherwise the team's assigned-request list route.
- My Tickets → tickets list (`Routes.tickets`).
- Inventory Items → the team's assigned-request list route. **GAP: no standalone inventory-catalog screen exists** — the tile opens the request list, not a catalog.
- Waiting ONUs → OLT list for the first pending-authorization request (`Routes.oltListFor(requestId)`), else the team's list route. **GAP: no global waiting-ONU screen exists** — waiting ONUs are request-scoped in the app.
- ONU Authorization → the first pending request's stage-aware detail (`Routes.detailRouteForRequest`, D18 — carries Authorize ONU), else the team's list route.
- Settings gear → **no settings screen exists in the app** (grep-confirmed), so the gear opens a small bottom sheet with the one setting the app already owns: theme System / Light / Dark via the existing `themeModeProvider` (uses `RadioGroup<ThemeMode>` — `RadioListTile` groupValue/onChanged are deprecated in Flutter 3.35).
- Logout icon → the existing logout (confirm dialog, same `_logout` path). The AppBar (`BrandedHeader`) keeps logo/title/theme-toggle/bell but drops its own logout button (now in the compact header) to avoid a duplicate logout.

**Request-list reachability after removing Recent Requests** (the team's assigned-request list must stay reachable): survey list via the Inventory Items tile + Waiting/Auth fallbacks; installation list via the Connection Flow tile (when creation is off) + Inventory tile + Waiting/Auth fallbacks; splicing/verification/closing lists via the Inventory tile + Waiting/Auth fallbacks. The `"+ New request"` button is shown only for the survey team (`showNewRequest`); other teams reach their list through the tiles above. The bottom navigation (`DashboardShell`) is unchanged — the dashboard is its home tab.

### D20 — files changed / added

- New `lib/features/dashboard/presentation/dashboard_tiles_providers.dart` — the 5 providers above (all `autoDispose`).
- Rewrote `lib/shared/widgets/team_dashboard_screen.dart` — `TeamDashboardScreen` keeps `featureName/defaultEmployeeLabel/defaultTeamLabel/listRoute/detailRouteFor/showNewRequest` but **dropped `pendingLabel`/`viewAllLabel` params**; AppBar keeps theme toggle + bell, no logout; `_refresh` now invalidates the summary + all 5 tile providers; `_DashboardBody` is now a `ConsumerWidget` (compact header + 5 tiles + sky New-request button); `_CompactHeader`, `_DashboardTile`, `_firstInstallationAssigned` helper (first row with status `installation_assigned`, else null), `_SettingsSheet`, `_ErrorView` kept; `_confirmLogout`/`_logout`/`_ThemeToggleAction`/`_NotificationBellAction` unchanged. Removed: `_GreetingBanner` (hero + GPS ribbon + PulseDot), `_CountStatTile`, Recent Requests/Tickets sections, View All button, `lottie`/`request_card`/`ticket_card`/`Ticket` imports.
- Edited `lib/core/router/team_module.dart` — `dashboardScreen` no longer passes `pendingLabel`/`viewAllLabel`; `TeamModule` keeps the fields (still asserted by `test/routing/team_module_dispatch_test.dart`).
- New `test/dashboard/dashboard_tiles_test.dart` — 13 tests (see verification).
- **pubspec.yaml / pubspec.lock / android/ untouched. No `.freezed.dart`/`.g.dart` touched, no build_runner run, no model changes — the `connection_request.g.dart` hand-edit line is untouched (still line 68).**

### D20 — tests rewired (dashboard entry points moved off the request card)

Four full-app test files navigated dashboard → detail by tapping the request number on the Recent Requests card; all now go through the tiles, with deterministic tile-provider overrides in each harness (the 4 int providers overridden; the pending-authorization provider stays live on the fake connection-request repo where the fixture holds installation work, overridden with an empty page where it does not):

- `test/installation/installation_routing_test.dart` — dashboard → installation detail now taps **'ONU Authorization'** (3 places); test 1 asserts the 5 tiles + no Recent Requests + no request number on the dashboard; test 2 renamed to 'Connection Flow tile loads the status-filtered installation queue' (taps 'Connection Flow').
- `test/installation/merged_screen_test.dart` — `_openDetail` taps **'ONU Authorization'**; stale viewport/`_settle` comments updated (no recent-request card, no PulseDot).
- `test/survey/survey_flow_test.dart` — dashboard → survey detail now taps **'Inventory Items'** → survey list → request number (2 tests); pending provider overridden with an empty page (its fake repo ignores the status filter and would otherwise report the survey request as pending); stale `_settle` comment updated.
- `test/routing/stage_detail_routing_test.dart` — installation case taps **'ONU Authorization'** (test renamed accordingly); survey case taps **'Inventory Items'** → list → 'CRQ-20261125-SURVEY'. D18 assertions unchanged (Installation detail + Complete Installation + Authorize ONU; Survey detail for the survey case).
- `test/routing/session_team_guard_test.dart` + `test/ispfinal_adversarial/adversarial_router_rebuild_test.dart` — tile providers overridden with deterministic values (0 / empty page) so no dashboard mount ever touches real Dio in tests (the guard test's own comment records why: a real Dio fetch schedules a zero-duration Timer that outlives the test). Stale PulseDot comments updated in both, plus `test/tickets/ticket_advance_flow_test.dart` (comment-only — that file mounts only ticket screens, no dashboard).
- **Drive-by fix in `adversarial_router_rebuild_test.dart`:** removed a pre-existing unused `material.dart` import (warning) and converted its dangling file-level `///` doc comment to `//` (info) — both pre-existing, neither caused by D20; the file now analyzes clean.
- Checked and NOT needing rewiring: `test/ispfinal_adversarial/adversarial_router_rebuild_test.dart` aside, `test/ispfinal_adversarial/adversarial_branding_shell_test.dart` mounts only the "no team" ComingSoon screen (no tiles); `test/survey/dashboard_repository_test.dart` is repository-level; `test/ispfinal_adversarial/adversarial_router_rebuild_test.dart`'s AppBar-title assertion still holds. The pre-existing failing test `test/installation/complete_installation_flow_test.dart` (imports nonexistent `RequestDetailScreen`) is out of scope, not fixed.

### D20 — verification (2026-11-27, VM)

- `flutter analyze lib` — **0 issues**. `flutter analyze` on lib + all 8 touched test files — **0 issues** (after the drive-by fix above; before it, 2 pre-existing issues in `adversarial_router_rebuild_test.dart` only).
- Full suite — **461 pass / 1 fail** (baseline 448 pass / 1 fail; **+13 new tests, all passing, zero new failures**). The 1 fail is the pre-existing `test/installation/complete_installation_flow_test.dart` compile failure, re-confirmed by running that file alone (+0 -1). The `create_request_flow_test.dart` tap warning seen in the suite output is a non-fatal hit-test warning — that file passes 7/7 on its own.
- New test file `test/dashboard/dashboard_tiles_test.dart` (13 tests, all pass): renders all five tiles with live counts and labels (2 flows, 0 tickets, 0 waiting, 47 inventory, 1 auth-pending; labels Available/Open/Total/Waiting/Pending; header Umair Shafique / Centralized Tech; New request present); Recent Requests is gone (also no View All, no GPS strip, no Good morning/afternoon/evening); tiles are compact: 85% width, ~47px tall; a count still loading shows a dash; a failed count falls back to 0; Connection Flow opens the New Request flow step (survey team); Connection Flow opens the team list when creation is off; My Tickets opens the tickets list; Inventory Items opens the team list (no catalog screen yet); Waiting ONUs opens the OLT list for the first pending request; ONU Authorization opens the first pending request detail; settings gear opens the theme sheet and persists the choice; logout icon asks for confirmation. Harness: tall viewport 800×1400 (ListView is lazy — all tiles + button must be built), `GoogleFonts.config.allowRuntimeFetching = false`, in-memory fake secure storage, `notificationUnreadCountProvider` overridden to 0, all 5 tile providers overridden with deterministic values, test `GoRouter` with stub destination routes, `ProviderContainer` + `UncontrolledProviderScope`.

### D20 — NOT verified / gaps (exact reasons)

1. **Not pushed** — push needs fresh approval after verification (per Haider's standing rule).
2. **No phone check yet** — the compact sizing (~47px tiles, 85% width) and the live counts are widget-tested only; verify on Haider's phone that the tiles look right, the counts match the live API, and each tile opens the right screen.
3. **ONU Authorization count is derived, not a real count** — no backend endpoint exists for a true pending-jobs count (see the tile data sources above). If Haider wants a true count, the backend developer must add an endpoint.
4. **My Tickets counts status OPEN only** — `IN_PROGRESS` / `WAITING_CUSTOMER` tickets are not included; no backend open-aggregate exists.
5. **No settings screen** — the gear opens a theme-only bottom sheet (the only setting the app owns). A real settings screen is a separate feature, not built here.
6. **No inventory-catalog screen and no global waiting-ONU screen** — both tiles fall back to the closest existing screens (team request list / request-scoped OLT list). Building either screen is a separate feature, not built here.

### D20 — phone checks (for Haider, after push + build)

1. Dashboard shows the 5 compact tiles with the live counts (flows 2, tickets 0 open, inventory 47, waiting 0, auth-pending 1 for Umair) and no Recent Requests / hero / stats anywhere.
2. Tap each tile — Connection Flow (New Request for survey / team list otherwise), My Tickets (tickets list), Inventory Items (team list), Waiting ONUs (OLT list for the pending request), ONU Authorization (first pending request's installation detail with Complete Installation + Authorize ONU).
3. Open the team's assigned-request list from the dashboard for each team (survey/installation/splicing/verification/closing) — confirm it is reachable without Recent Requests.
4. Settings gear opens the theme sheet; changing the theme persists across an app restart. Logout icon asks for confirmation and signs out.
5. Tiles look compact on his phone (~47px tall, 85% width, centered) — confirm the size feels right.

## D22 — Survey dashboard UI fixes (2026-11-27, Haider's spec from his screen recording)

UI/layout ONLY — no functionality or data logic touched (`dashboard_tiles_providers.dart` untouched; every tile's tap target/route unchanged; the Connection Flow → New Request and Inventory/Waiting → survey-list navigation from the video is NOT part of this fix). Video evidence: 18s recording, 1080×2436, light + dark theme — zig-zag count/label alignment, "ONU Authorization" title running into the "Pending" label, bright-red logout circle, theme + bell in the app bar with gear in the user section, big empty space below "+ New request".

### D22 — fix 1: count/label alignment

- The count + label on every tile now sit in a column with a **fixed minimum width of 88dp** and `crossAxisAlignment: center`, so number and label share one center line on all five tiles.
- Title is in `Expanded` with `maxLines: 1` + `TextOverflow.ellipsis`, with a **12dp gap** between title and count block — a long title ("ONU Authorization") can never touch the count block.
- All five tiles have exactly the same height and padding (same structure, same `EdgeInsets.symmetric(vertical: 7, horizontal: 12)`).
- **Min-width, not hard width (deliberate):** on a real phone every label fits in 88dp (longest is "Available" at ~60dp in Plus Jakarta Sans 11px), but a wider font grows the column instead of wrapping the label — the widget-test fallback font needs ~101dp for "Available" and wrapped it to two lines at a hard 88, breaking the tile height (60px vs 49px). `BoxConstraints(minWidth: 88)` keeps the spec on real phones and never wraps.

### D22 — fix 2: header cleanup

- All action icons are grouped in the **app bar** (right side, in order): theme toggle, notifications bell, settings gear.
- Logout moved **inside the settings sheet** as a plain text row (error-coloured icon + text, no background). Tapping it closes the sheet and runs the **same** `_confirmLogout` dialog the dashboard always used — no second dialog was built. The bright-red logout circle in the compact header is gone; the compact header is now name + team only.
- `BrandedHeader` gained an optional `brandMarkHeight` param (other screens keep the legacy 44×44 box unchanged).

### D22 — fix 3: empty space + polish

- "+ New request" is **pinned at the bottom** of the dashboard's own layout (`Column` + `Expanded` ListView + `SafeArea` button, 16dp margins, kit Rule 12). Checked `DashboardShell` first: it only dispatches to the team's screen and has **no bottom nav**, so no second bottom bar can clash.
- The five cards stay in a `ListView` (inside the `Expanded`) so they scroll when there are more items; pull-to-refresh still works (`RefreshIndicator` wraps the list).
- Team subtitle ("Centralized Tech") now uses the stronger `subtitleStrong` tone instead of `onSurfaceVariant`:
  - Light: `#47536B` on `#F4F6FA` = **7.14:1** (was `#5C6880` at 5.18:1 — passed AA but read washed out at 14px).
  - Dark: `#94A3B8` on `#0B132B` = **7.17:1** (same value as the dark `onSurfaceVariant`, kept deliberately — darkening it would only lower the contrast).
  - Both asserted ≥ 4.5:1 by a WCAG contrast-ratio unit test in `dashboard_tiles_test.dart`.
- Malik Fiber logo in the app bar is bigger: `brandMarkHeight: 32`. The asset is 180×58 with transparent padding, so the old 44×44 box rendered the visible mark only ~14dp tall; at height 32 the image is ~99×32 and the mark ~23dp tall. No rebrand — size only.
- **Known consequence (recorded, not hidden):** the 32dp logo (~99dp wide) plus three 48dp app-bar icons leaves ~65dp for the title on a 360dp phone. "Survey" fits; the longer team titles ("Installation", "Verification", ~100dp) will ellipsize in the app bar — the header already handles that with ellipsis, and the full team name stays visible in the subtitle below. A 32dp-tall logo and a full long title are mutually exclusive on 360dp with three icons; Haider's spec chose the logo + icons.

### D22 — files

- `lib/shared/widgets/team_dashboard_screen.dart` — tile count column, title ellipsis, grouped app-bar icons, logout in settings sheet, pinned button, compact header without icons, `subtitleStrong` subtitle.
- `lib/shared/widgets/branded_header.dart` — optional `brandMarkHeight` param (dashboard passes 32).
- `lib/core/theme/field_ops_design_tokens.dart` — `subtitleStrong` in both token classes (light `#47536B`, dark `#94A3B8`) with the contrast ratios in the comments.
- `test/dashboard/dashboard_tiles_test.dart` — 13 existing tests updated/kept (settings test now also asserts the Log out row; logout test now goes through the sheet), +8 new D22 tests (see verification).
- **Untouched:** `dashboard_tiles_providers.dart`, all models, pubspec, android/. No build_runner, no model changes.

### D22 — verification (2026-11-27, VM)

- `flutter analyze lib` — **0 issues**. `flutter analyze` on lib + the touched test file — **0 issues**.
- `flutter test test/dashboard/dashboard_tiles_test.dart` — **21 pass / 0 fail** (13 D20 tests + 8 new D22 tests, zero failures). New tests: action icons grouped in the app bar; count block centered with min-width 88 + title ellipsis + ≥12dp gap; all five tiles identical height (49px in the test env) and padding; New request button pinned at bottom (button bottom at 1384 on the 800×1400 viewport); logo height 32; subtitle uses `subtitleStrong` in light theme; dashboard renders in dark theme with the dark subtitle (all tiles + counts + button present, no exception); subtitle contrast ratio ≥ 4.5:1 in both themes (computed 7.14 light / 7.17 dark).
- `test/ispfinal_adversarial/adversarial_branding_shell_test.dart` — **5 pass / 0 fail** (adjacent file that mentions "Log out"; it tests the no-team ComingSoon screen, unaffected by this change).
- Full suite NOT run (another agent is working in this repo on D21 concurrently) — run it before the push.
- **Not phone-verified:** the alignment, icon grouping, pinned button, subtitle strength and logo size are widget-tested only; confirm on Haider's phone in both themes (see phone checks).

### D22 — phone checks (for Haider, after push + build)

1. Light theme: all five tiles show number + label on one shared center line (2/Available, 0/Open, 47/Total, 0/Waiting, 1/Pending); "ONU Authorization" title never touches "Pending".
2. Dark theme: same alignment; subtitle "Centralized Tech" reads clearly in both themes.
3. App bar (right side): theme toggle, bell, settings gear — all three together; no gear or logout in the user section below; no red logout circle anywhere.
4. Settings gear → sheet shows Theme options + a "Log out" row at the bottom; tapping it asks "Log out?" first, Cancel stays signed in.
5. "+ New request" stays pinned at the bottom even when scrolling the tiles; no big empty space below it.
6. Logo next to "Survey" is visibly bigger than before. Note: on the Installation/Verification dashboards the app-bar title may shorten with "…" on a narrow phone — the team name is still shown in full in the subtitle below; say if that bothers you.

## D21 — Barcode MAC scanner + previous-stage chips + unified voice notes + display name "ISP 360" — IMPLEMENTED + VERIFIED 2026-11-27 (NOT pushed)

Haider's request (2026-11-27 ~10:33 PKT, approved ~10:46 PKT with the BARCODE scanner choice, plus the mobile display name set to "ISP 360" in the same message): six items — (1) barcode MAC scanner in installation, (2) previous-stage data behind top chips, collapsed by default, (3) voice-note recording unified to the survey pattern, (4) voice-note display/playback unified to the survey `VoiceNoteBubble` everywhere, (5) the other audit bugs in those areas, (6) display name → "ISP 360". Ticket-discussion voice (`ticket_detail_screen.dart:549`, mic = "coming soon") is OUT OF SCOPE — it needs a backend voice endpoint decision first; untouched. **NOT pushed** — push needs fresh approval after verification. D22 (dashboard UI fixes) landed in the same tree in parallel; D23 is queued behind D21.

### D21 — scanner (item 1)

- **Package resolution — PROVEN on the VM:** `mobile_scanner: ^7.5.0` resolves on Flutter 3.35.2 / Dart 3.9.0. Baseline `flutter pub get` fails before any change (`sdk: ^3.9.2` vs VM Dart 3.9.0), so the SDK constraint was temporarily lowered to `^3.9.0` (marked `# LOCAL ONLY`) only to resolve the package, then **restored to `^3.9.2`** after final verification; `pubspec.lock` `sdks:` restored to `dart >=3.9.2 / flutter >=3.35.6`. `mobile_scanner: ^7.5.0` stays in both files. No `flutter` command was run after the restore (the VM `pub get` would fail on the SDK constraint; `.dart_tool/package_config.json` stays valid). Lock side effects of the resolve: `google_fonts 6.3.3` added (was in pubspec but missing from the old lock), `path_provider_android 2.3.1 → 2.2.23`, `jni`/`jni_flutter`/`jni_util` removed.
- **New file** `lib/features/installation/presentation/mac_scan_sheet.dart`: `classifyScannedBarcode(String)` runs the value through the existing `normalizeMacAddress` — parses as a MAC → fills the MAC field; does NOT parse → shows the scanned value with **"Use as serial"** (barcodes often encode the serial) or **"Scan again"**. `showMacScanSheet()` opens a bottom sheet (85% height, a sheet NOT a new route) with `MobileScanner`; camera error → short explanation + "Enter manually". Manual text entry always remains as fallback. Serial field unchanged (free text, max 150).
- **Android:** CAMERA permission added to `android/app/src/main/AndroidManifest.xml`; `android/app/build.gradle.kts` `minSdk = 23` (was `flutter.minSdkVersion`, default 21 — mobile_scanner's Android library requires minSdk 23 = Android 6.0, 2015). **iOS:** `NSCameraUsageDescription` already existed in `ios/Runner/Info.plist`; no change needed there. No backend endpoints.

### D21 — previous-stage chips (item 2)

- **New file** `lib/shared/widgets/stage_chips.dart`: `StageChips` (horizontal pills, one open at a time) + `CollapsibleStageSection` (single block behind its own chip, collapsed by default). Only stages/groups that actually have data get a chip.
- **Installation detail** (`installation_request_detail_screen.dart`): the survey-notes quote, locations, PPPoE + inventory cards moved out of `_OverviewSection` into a 4th **"Previous"** tab (`_PreviousSection`, reusing the existing `_SectionTabBar` / `_jumpTo` mechanism), built only while the tab is open; gated by `_hasPreviousData`. Overview now shows only customer hero, action dock, Authorize ONU, Pricing.
- **Splicing detail** (`splicing_request_detail_screen.dart`, rewritten): `StageChips` (Survey / Installation / Notes, only when data exists) + open block; Notes renders `VoiceNoteBubble` per voice URL (the raw-URL text is gone).
- **Verification/Closing detail** (`team_stage_detail_sections.dart`, now StatefulWidget with `playingVoiceNoteUrl`): groups behind chips — Notes / Items / Documents / PPPoE & inventory / Charges / Timeline / Stage data, only non-empty. **Grouped by section, NOT by stage** — true per-stage attribution is impossible from the payload (recorded limitation, not a bug); `stageData` is the raw backend map, reused, no model change.
- **Survey detail** (`survey_request_detail_screen.dart`): the Inventory-approval card is behind a `CollapsibleStageSection` ("Inventory approval" chip).
- Completion forms themselves contain zero previous-stage data (unchanged); the data lived on the detail screens, which is where the fix went.

### D21 — voice unification (items 3 + 4)

- **New file** `lib/shared/voice/voice_recorder_controller.dart`: ONE shared voice engine (`ChangeNotifier`) replacing the four copy-pasted state machines (survey, installation, splicing, shared completion form). Mic permission (`initMic` / `retryMicPermission`), `busy` guard, AAC-LC `.m4a` temp files (`<prefix>_<epoch>.m4a`), 1-s ticker, 10 MB cap, `playRecording()` (local) + `playUrl(url)` (remote, toggle-by-URL), `handlePlaybackComplete()` wired to `AudioPlayer.onPlayerComplete`, `clearRecording()`. Pure helper `voiceStopError({path, exists, sizeBytes})`.
- **Survey stays the reference pattern** (`submit_survey_screen.dart`, now on the controller, `filePrefix: 'survey'`): 76px mic circle, timer, waveform bars hidden when idle, "Or tap here to type instead", recorded note as `VoiceNoteBubble` + delete, NO re-record, inline mic-permission error + "Open settings" retry, 10 MB cap, temp file `survey_<ts>.m4a`.
- **Installation** (`complete_installation_screen.dart`, `filePrefix: 'installation'`): same survey layout now — waveform hidden when idle (was dimmed-when-idle), inline mic-permission error + "Open settings" (was snackbar-only on tap), `VoiceNoteBubble` + delete; the old inline play row (IconButton + "Voice note attached" text + Remove) is gone. MAC field gained the scan suffix icon (`Icons.qr_code_scanner`, tooltip 'Scan barcode').
- **Splicing** (`complete_splicing_screen.dart`, rewritten on the controller): no `VoiceNoteSection`, no re-record, no dead Play.
- **Shared completion form** (`team_stage_detail_screen.dart`): detail playback via controller (`playUrl`, `playingVoiceNoteUrl`); completion form on the controller (`filePrefix: 'stage'`), survey layout.
- **`lib/shared/widgets/voice_note_section.dart` — DELETED** (no callers left; with it went the Re-record button, the dead Play button, and the stale docstring).
- **`VoiceNoteBubble.durationLabel` now optional `String?`** (`ops_widgets.dart`) — remote notes carry no duration; label omitted when unknown.
- **`onPlayerComplete` reset on EVERY player** — previously there were ZERO `onPlayerComplete` subscriptions in `lib/`; the play/pause icon now flips back to play at natural finish everywhere, and detail playback shows the playing state (the button used to always read "Play voice note").
- Waveform bars stay decorative everywhere (fixed height arrays, never real audio levels) — no fake "live" behaviour added.

### D21 — audit bugs fixed (item 5)

- (a) Splicing Play was DEAD (`complete_splicing_screen.dart:121-122` passed no `onPlay` while `voice_note_section.dart:133-140` rendered an enabled no-op `onPlay ?? () {}` and its docstring claimed a disabled button) — fixed by the rewrite + the widget's deletion; Play now plays.
- (b) Splicing detail voice notes unplayable (raw URL text) — now `VoiceNoteBubble` per voice URL.
- (c) Play/pause stuck after finish — `onPlayerComplete` reset on every player.
- (d) Splicing stop reported the wrong error (a MISSING recorded file was reported as "Voice note is too large (max 10 MB)") — `voiceStopError`: missing file → generic failure, oversize → the 10 MB message.
- (e) Installation had no inline mic-permission UI — now the survey's inline error + "Open settings" retry.
- (f) Splicing `_toggle` race (no `_busy` entry guard; double-tap during start could double-start) — the shared controller's `busy` guard.
- (g) Waveform bars decorative — left as-is, not presented as live levels.

### D21 — display name (item 6)

- Android `android:label` `isp_onlinecer` → `"ISP 360"` (`AndroidManifest.xml`); iOS `CFBundleDisplayName` "Isp Onlinecer" → `"ISP 360"` (`ios/Runner/Info.plist`, `CFBundleName` unchanged). Package/bundle IDs UNCHANGED. No other file overrides the label.

### D21 — files

- **Created:** `lib/shared/voice/voice_recorder_controller.dart`, `lib/features/installation/presentation/mac_scan_sheet.dart`, `lib/shared/widgets/stage_chips.dart`, tests `test/shared/voice_recorder_controller_test.dart` (7), `test/shared/mac_scan_test.dart` (6), `test/shared/stage_chips_test.dart` (3), `test/splicing/splicing_detail_chips_test.dart` (4), `test/splicing/splicing_voice_bubble_test.dart` (1), `test/stage_shared/stage_detail_chips_test.dart` (5).
- **Modified:** `pubspec.yaml` (+ `mobile_scanner: ^7.5.0`; sdk restored to `^3.9.2`), `pubspec.lock`, `android/app/src/main/AndroidManifest.xml` (CAMERA + label), `android/app/build.gradle.kts` (minSdk 23), `ios/Runner/Info.plist` (display name), `lib/shared/widgets/ops_widgets.dart` (optional `durationLabel`), `lib/features/survey/presentation/submit_survey_screen.dart`, `lib/features/installation/presentation/complete_installation_screen.dart`, `lib/features/splicing/presentation/complete_splicing_screen.dart`, `lib/features/stage_shared/presentation/team_stage_detail_screen.dart`, `lib/features/installation/presentation/installation_request_detail_screen.dart`, `lib/features/splicing/presentation/splicing_request_detail_screen.dart`, `lib/features/stage_shared/presentation/team_stage_detail_sections.dart`, `lib/features/survey/presentation/survey_request_detail_screen.dart`, `test/installation/merged_screen_test.dart` (+3 D21 tests), `test/survey/survey_review_detail_test.dart` (see verification — updated for the collapsed card), `test/installation/installation_routing_test.dart` (see verification — updated for the Previous tab), `test/stage_shared/document_download_test.dart` (row-tap test now taps the 'Documents' chip first; also fixed a pre-existing info lint at line 14, `bearer <redacted>` → `bearer token` in a doc comment).
- **Deleted:** `lib/shared/widgets/voice_note_section.dart`.
- **Untouched:** all models — no `*.freezed.dart` / `*.g.dart` changes, build_runner NOT run. The `connection_request.g.dart` hand-edit at **line 68** (`'item_requests': instance.itemRequests?.map((e) => e.toJson()).toList(),`) verified intact after the work.

### D21 — verification (2026-11-27, VM)

- `flutter analyze lib` — **0 issues**. Analyze on all touched test files — **0 issues**.
- New/changed test files pass standalone: controller 7/7, mac_scan 6/6, stage_chips 3/3, splicing chips 4/4, splicing bubble 1/1, stage chips 5/5, merged_screen + document_download 13/13.
- **Full suite, first run: 495 pass / 3 fail.** Baseline was 461 pass / 1 fail (D20, before D22's +8 and D21's +29 = 498 total), so 2 unexpected failures — both D21 follow-on breaks in OLD tests, not app bugs:
  1. `test/installation/installation_routing_test.dart` ("installation detail shows customer/plan/team and read-only survey notes") — the test scrolled to `SURVEY NOTES`, which now lives behind the "Previous" tab and is not built by default (`Bad state: No element` from `scrollUntilVisible`). Fixed by tapping the 'Previous' tab first, then asserting (notes + locations + coordinates all still asserted, now via the tab).
  2. `test/survey/survey_review_detail_test.dart` ("review case: Inventory Approval card shows what was approved") — two causes: the card is now collapsed behind the "Inventory approval" chip (child not built until tapped), and the chip row is a horizontal `SingleChildScrollView`, so the bare `scrollUntilVisible` found 2 `Scrollable`s (ambiguous). Fixed by naming the vertical detail list explicitly (`find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down)`), tapping the chip, then scrolling to the card.
- **Full suite, re-run after the fixes: 497 pass / 1 fail** (498 total) — the only failure is the pre-existing `test/installation/complete_installation_flow_test.dart` compile failure (imports nonexistent `RequestDetailScreen`), out of scope, do NOT fix.
- Test lessons (kept for future work): `AudioRecorder`'s constructor touches `ServicesBinding` — use `testWidgets`; record + audioplayers method channels must be mocked for the whole file (the controller's `dispose()` is fire-and-forget, so clearing mocks in `tearDown` lets a late dispose hit an unmocked channel); audioplayers `play()` in tests waits 30s for a "prepared" event that never comes (pump 31s to reach the timeout failure path); audioplayers keeps shared static state in the isolate, so the splicing bubble playback test lives in its own file to pass deterministically; `ListView` only builds visible children (use an 800×1400 viewport or `scrollUntilVisible`); once a chip group is open its section title repeats the chip label — scope chip taps with `find.descendant(of: find.byType(StageChips), ...)`; `VoiceNoteBubble` is an `InkWell` (whole bubble tappable); `pumpAndSettle` fast-forwards past a snackbar's 4s lifetime — use bounded pumps for snackbar assertions; mobile_scanner channel mock: `'state'` → 1 (authorized), `'start'` → `PlatformException(code: 'MOBILE_SCANNER_CAMERA_PERMISSION_DENIED')` (note: `PlatformException` has NO const constructor).
- **Not verified on the VM (no camera, no phone):** a real barcode scan on a device label, the MAC fill / serial offer on a real phone, the "ISP 360" name on the phone's home screen. See phone checks.

### D21 — phone checks (for Haider, after push + build)

1. **Scanner:** open a real installation → tap the scan icon on the MAC field → point the camera at a device label barcode. If the barcode is a MAC, the MAC field fills (format `AA:BB:CC:DD:EE:FF`); if it is a serial, the sheet shows the value with "Use as serial" (fills the serial field) and "Scan again". Deny the camera permission once → short explanation + manual entry still works; allow it → scanner opens. Typing the MAC by hand still works as before.
2. **Chips:** installation detail — Overview shows no survey notes; tap "Previous" → survey notes quote, Saved Locations, PPPoE, inventory appear; tap it again (or another tab) → they hide. Splicing detail — Survey / Installation / Notes chips appear only where data exists; a voice note in Notes plays via the bubble. Verification/Closing detail — Notes / Items / Documents / PPPoE & inventory / Charges / Timeline / Stage data chips, same behaviour. Survey detail — "Inventory approval" chip reveals the approval card (Fiber Cable, 80m requested / 80m approved).
3. **Voice:** record a note on survey, installation, splicing and the verification/closing form — same 76px mic + timer + bubble + delete everywhere, no Re-record button anywhere. Play a note to the end → the icon flips back to play (no stuck pause icon). On installation, deny mic permission → inline error with "Open settings" appears (not just a snackbar).
4. **Display name:** the app shows as **"ISP 360"** on the phone's home screen / app drawer (Android + iOS).
5. D22 phone checks (dashboard) still apply on the same build — see the D22 section above.

### D23 — Connection Flow tile → requests list (2026-11-27, Haider)

- **Tile change** (`team_dashboard_screen.dart`): the Connection Flow tile's `onTap` is now always `context.push(listRoute)` — the `onNewRequest` branch is deleted and both doc comments updated. The create flow is NOT lost: the pinned bottom "+ New request" button (D22) still opens the form. No route, provider, or model change.
- **Known consequence (not a bug, flag it):** the list is stage-scoped, so the survey list can be EMPTY while the tile says 2 Available — the tile counts team flows, the list shows that stage's requests. Haider's own video showed exactly this (empty "Survey Requests" list). That is existing list behaviour, not something the tile change creates. A global (all-stages) requests list does not exist; if Haider wants one, that is a separate feature.

### D23 — survey-submit Lottie → native success moment

- **New file** `lib/shared/widgets/success_moment.dart`: `SuccessMoment` — pure Flutter, no Lottie, no Rive, no new dependency. Check badge (kit status success `#4ADE80`, dark-navy check) pops in with an elastic overshoot (~350ms); ONE expanding ring in the theme sky primary fades out — the "Signal" pulse, Onlinecer's living thing — and the success WORDS appear ("Survey submitted" / "Review confirmed" + `request number  •  new status`, e.g. `CRQ-20261001-ABCD  •  installation assigned`). Total ~1.4s (faster than the 1.8s Lottie — Rule 5: an animation that makes a task slower is wrong), plays once, never loops. Reduced-motion aware: with `MediaQuery.disableAnimations` the final state renders statically and completes right away.
- **Screen** (`submit_survey_screen.dart`): `_SuccessOverlay` is now a plain locked shell (`barrierDismissible: false`, `PopScope(canPop: false)`) rendering `SuccessMoment`; the `lottie` import is gone from this file. The submitting state was already a native 22px `CircularProgressIndicator` — untouched. Kept: the lock, auto-advance to the survey list, and the voice-note warning snackbar ordering (warning shown AFTER the overlay, before navigation). The request number/status are captured in `_submit()` before the overlay — the controller's Phase D refetch invalidates the detail, so reading it afterwards would come back empty.
- **NOT touched:** the other Lottie uses stay — `success_checkmark.json` as a 22×22 icon in the installation / splicing / verification-closing success SnackBars, and `empty_list.json` in the request list / notifications / tickets. Survey only, on Haider's word. `pubspec.yaml` keeps `lottie: ^3.1.2`.
- **Dead asset deleted:** `assets/lottie/login_loading.json` (0 usages in `lib/`) + its entry in `test/shared/lottie_assets_test.dart` (now asserts only `empty_list.json` + `success_checkmark.json`).

### D23 — double-submit guard + friendly errors

- **Controller** (`submit_survey_providers.dart`, `SubmitSurveyController.submit()`): `if (state.isSubmitting) return null;` at the top, before validation — two taps in the same frame (before the first rebuild disables the button) used to fire two `POST .../complete-survey` calls; the second call is now a no-op.
- **Generic catch:** no longer shows raw `e.toString()` (e.g. a `SocketException`) — the fallback is `"Couldn't reach the server. Check your connection and try again."` `ApiException` messages are already user-facing and stay as-is.
- **For the record:** the audit found NO dead buttons on survey submit and NO stuck-spinner path (button re-enables on every error path) — nothing else was changed there.

### D23 — files

- **Created:** `lib/shared/widgets/success_moment.dart`, `test/shared/success_moment_test.dart` (4).
- **Modified:** `lib/shared/widgets/team_dashboard_screen.dart` (tile onTap + 2 doc comments), `lib/features/survey/presentation/submit_survey_screen.dart` (overlay → SuccessMoment, headline/subtitle capture, lottie import removed), `lib/features/survey/presentation/submit_survey_providers.dart` (isSubmitting guard + friendly error), `test/dashboard/dashboard_tiles_test.dart` (Connection Flow test → "opens the team list"), `test/survey/submit_survey_feasibility_screen_test.dart` (+1 D23 screen test: success moment with words, then lands on the list), `test/survey/submit_survey_controller_review_test.dart` (+2 D23 tests: double-submit = 1 POST, generic error = friendly message).
- **Deleted:** `assets/lottie/login_loading.json`.
- **Untouched:** all models — no `*.freezed.dart` / `*.g.dart` changes, build_runner NOT run. The `connection_request.g.dart` hand-edit at **line 68** (`'item_requests': instance.itemRequests?.map((e) => e.toJson()).toList(),`) verified intact after the work. `pubspec.yaml` / `pubspec.lock` untouched (VM runs `--no-pub`; the PC toolchain resolves `sdk: ^3.9.2`).

### D23 — verification (2026-11-27, VM)

- `flutter analyze --no-pub lib` + all touched test files — **0 issues** (one warning fixed during the work: a redundant `?.` on the non-nullable `request` field in the new subtitle capture).
- Targeted files: **42 pass / 0 fail** (SuccessMoment 4/4, feasibility screen 6/6 incl. the new D23 test, controller 7/7 incl. the 2 new D23 tests, dashboard 21/21, lottie assets 4/4).
- **Full suite: 502 pass / 1 fail** (baseline 497/1, +7 new tests, −2 removed `login_loading.json` lottie tests = 503 total; zero new failures — the only failure is the pre-existing `test/installation/complete_installation_flow_test.dart` compile failure, imports nonexistent `RequestDetailScreen`, out of scope).
- Test lessons (kept for future work): `MediaQuery` cannot be read in `initState` — the reduced-motion branch moved to `didChangeDependencies` (first fix attempt threw `dependOnInheritedWidgetOfExactType() was called before initState() completed`); asserting a bare request number in the success test matched twice (work-order header + subtitle) — assert the full subtitle line instead.
- **Not verified on the VM (no phone):** the real success animation on a phone (timing/feel of the pop + ring), the Connection Flow tile tap on a real phone. See phone checks.

### D23 — phone checks (for Haider, after push + build)

1. **Connection Flow:** tap the tile → the connection requests list opens (NOT the New Request form). The pinned "+ New request" button at the bottom still opens the form. NOTE: on the survey team the list may be empty ("No connection requests yet") while the tile says 2 Available — that is the stage-scoped list, expected for now; say if you want a global all-stages list instead.
2. **Success moment:** submit a survey (Feasible) → a green check pops in with a sky ring and the words "Survey submitted" + the request number and new status, then the screen lands back on the survey list after ~1.4s. Review mode shows "Review confirmed" instead. The overlay cannot be dismissed early (back button locked for the moment).
3. **Double-tap:** tap Submit twice as fast as you can → only one request is sent (the request completes once, no duplicate on the server).
4. **Friendly error:** turn off data/Wi-Fi mid-submit (or submit with the server unreachable) → the error reads "Couldn't reach the server. Check your connection and try again." (not raw Dart text), and tapping Submit again retries.

### D24 — closing activation screen (2026-11-27, Haider's spec + logo + stale-state fix)

- **Spec (verbatim requirements, pasted by Haider):** (1) call `POST /api/mobile/connection-requests/{id}/complete-closing`; (2) after a successful response, read `response.data.data.activation`; (3) display `activation.pppoe_username`, `activation.pppoe_password`, `activation.portal_email`, `activation.portal_password` on the success screen; (4) show `response.data.message`; (5) refresh the connection-request list / dashboard after closing, because the status becomes `connected`; (6) if `activation.radius_synced === false`, show a warning that RADIUS synchronization failed. **Plus Haider's addition (12:03 PKT):** back press must NOT dismiss the success screen (lock it like D23's overlay); an explicit Close button (only way out, goes to the refreshed list); a Take Screenshot button that captures the credentials card as a PNG to save/share with the customer.
- **Activation shape (from the spec — never seen live yet):** `response.data.data.activation = {pppoe_username, pppoe_password, portal_email, portal_password, radius_synced}`. Parsed leniently by hand, NO codegen, NO build_runner: `ClosingActivation.fromJson` (`lib/features/closing/models/closing_activation.dart`) — blank strings → null, non-bool `radius_synced` → null, numeric values coerce to strings. `activation` absent / null / not a Map (older responses) → `TeamStageCompletionResult.activation` is null and the screen shows the normal success WITHOUT the activation card — never a crash. The request body of complete-closing is UNCHANGED (endpoint + body already existed: `app_constants.dart`, `team_stage_config.dart`).
- **Screen** (`lib/features/closing/presentation/closing_success_screen.dart`, new): `ClosingSuccessArgs` (message, activation, voiceNoteWarning, listRoute) + `ClosingSuccessScreen` (StatefulWidget, injectable `screenshotSaver` defaulting to `const ScreenshotSaver()`). Layout, top to bottom: `SuccessMoment` headline "Closing complete", subtitle = server message ?? "Status: Connected" — plays once, stays, **NO auto-advance** (the technician must read/copy first); voice-note warning line if present; `_RadiusWarning` card (errorContainer, warning icon, exact phrase **"RADIUS synchronization failed"** + "The connection is closed, but the RADIUS sync did not complete.") shown ONLY when `radiusSynced == false` — the activation values stay visible alongside it; `_ActivationCard` (OpsCard) wrapped in a `RepaintBoundary` (GlobalKey) with the four credential rows — label + value + copy button ("… copied" snackbar), password rows masked with `•` until the eye toggle reveals them, a null value shows "—" with copy disabled; the card renders only when `activation.hasAnyValue`. Bottom buttons (Rule 12): "Take Screenshot" (OutlinedButton, hidden when there is no activation) above "Close" (FilledButton → `context.go(listRoute)`).
- **Lock (Haider's addition):** `PopScope(canPop: false)`, `automaticallyImplyLeading: false` (no app-bar back button), title "Closing complete". System back / app-bar back do nothing; the ONLY way out is Close.
- **Take Screenshot (Haider's addition):** captures the `RepaintBoundary` at pixelRatio 3.0 → PNG bytes → `ScreenshotSaver.savePng` (`lib/features/closing/data/screenshot_saver.dart`, new, const). NO new dependency: save via the D19 `DocumentDownloader` pattern — temp dir via `path_provider`, open via `url_launcher` (`LaunchMode.externalApplication`); the technician shares onward from the system viewer / gallery. File name `closing-activation-<ms>.png`. Snackbars: "Screenshot saved — opening…" / "Screenshot saved to <path>" / failure "Could not save the screenshot. Try again." Button shows a spinner + "Saving…" while saving, double-tap guarded. A saved-but-unopenable file still counts as saved (`ScreenshotSaveResult(savedPath, opened)`).
- **Router** (`app_router.dart`): `Routes.closingSuccess = '/closing/requests/:id/success'` + `closingSuccessFor(id)` + GoRoute guarded like closingDetail (`SessionTeamGuard`, expectedTeam closing, stageAware: true). Builder reads `state.extra as ClosingSuccessArgs?`; a deep link without `extra` renders a plain success with a working Close button, never a crash.
- **Form wiring** (`team_stage_detail_screen.dart` `_submit`): after the voice-note upload + refresh, if `config.isTerminal` (closing) → `context.push(Routes.closingSuccessFor(requestId), extra: ClosingSuccessArgs(...))` and return. Verification is UNCHANGED (snackbar + `context.go(listRoute)`).
- **Copy robustness (small fix found while testing):** `_CredentialRowState._copy` now catches a `Clipboard.setData` failure and shows "Could not copy. Try again." instead of claiming the copy worked (widget tests leave the clipboard channel unmocked, which is how this surfaced).

### D24 — stale state after stage submit: root cause + fix (Haider: "form submit kar ke page refresh karna parta hai, warna purana hi dikhta hai")

- **Root cause (found by reading the submit paths, not by guessing):** after a successful stage submit, survey / installation / splicing invalidated ONLY `connectionRequestDetailProvider(id)` (via `refreshConnectionRequestDetail`); verification / closing invalidated the stage detailProvider + the shared detail + `listPageProvider(1)` only. NOBODY invalidated: the other list families, the dashboard tile providers, or the stage detail providers. AND the list providers are plain `FutureProvider.family` — NOT autoDispose — while the list screens keep rows in LOCAL state (`PaginatedRequestListScreen._requests`, loaded once in `initState` from `pageProvider(1)`). So after `context.go(listRoute)` the list remounted but served the CACHED page, and the request still showed its old stage until the user pulled to refresh (`_refresh()` invalidates page 1). The dashboard's pending-authorization tile reads the same cached installation page, so it went stale too. The installation screen's comment "Fresh list instance refetches, so the completed request leaves the queue" was WRONG under that code.
- **Fix — one central helper** (`lib/features/survey/presentation/connection_request_providers.dart`): `refreshAfterStageSubmit(ref.invalidate, id)` invalidates the shared detail (id), the splicing / verification / closing detail providers (id), ALL five list families (whole family = every loaded page), `dashboardSummaryProvider`, and all five dashboard tile providers. **Signature note:** it takes `ref.invalidate` as a tear-off (`void Function(ProviderOrFamily provider) invalidate`), NOT the ref itself — the call sites hold two different ref types that share no common interface (`Ref` in the stage controllers, `WidgetRef` in the completion form) while both expose an identical `invalidate(ProviderOrFamily)` method (the first attempt passed `ref` and analyze failed with `argument_type_not_assignable`). **Import-cycle note (in code):** this file is imported by the stage providers it invalidates, so the imports are circular at library level — legal Dart (all providers are lazily-initialised top-levels, nothing runs at import time).
- **Call sites (4, all before navigating):** `submit_survey_providers.dart`, `installation_providers.dart`, `splicing_providers.dart` (each replaced `refreshConnectionRequestDetail(ref, id)`), and `team_stage_detail_screen.dart` `_submit` (replaced the three old invalidations). NO manual refresh button was added — the refresh is automatic; existing pull-to-refresh stays as-is.
- **Finishing pass (whole submit → refresh flow, all five stages):** verified every submit flow ends with `context.go(listRoute)` after the invalidation — survey → surveyList (D23 overlay), installation → installationList, splicing → splicingList, verification → listRoute, closing → success screen → Close → listRoute. Verified `inboxPageProvider` IS the team's family provider (`team_module.dart`: survey → `connectionRequestsProvider`, installation → `installationRequestsProvider`, etc.), so invalidating the family invalidates exactly what the paginated list screen reads. Two stale comments corrected to name the real mechanism: "Fresh list instance refetches…" → D24 note in `complete_installation_screen.dart` and `submit_survey_screen.dart`. Nothing else in the flow needed changing.

### D24 — logo → techtis globe (Haider: "app ka logo ye lagao")

- **Source:** `~/workspace/user/media_library/image/techtis.png` — 402×395 RGBA (transparent), globe in the centre with 4 chevrons (red / blue / green / yellow-orange). New asset `assets/images/techtis_logo.png` (44,494 bytes, copied verbatim).
- **In-app brand mark:** `branded_header.dart` `buildBrandMark` now uses `assets/images/techtis_logo.png` in both branches (the old `malik_fiber_logo.png` was used ONLY there — login and splash never used it). Side effect: the new asset is near-square, so at height 32 it is ~32dp wide — the D22 narrow-phone title flag resolves itself (more room for the title).
- **In-app splash** (`splash_screen.dart`): `Image.asset('assets/images/techtis_logo.png', height: 72)` above the "ISP 360" text in the identity card; `SignalPulse` stays (the screen's one living element).
- **Login — deliberately NOT changed:** the login's top-left mark is the animated `SignalPulse` + "ISP 360" text (Rule 14 living logo) — placing the static PNG there would crowd / kill the living element. Flagging it plainly here so Haider can overrule it; no other login change.
- **Launcher icon:** Android `mipmap-mdpi/hdpi/xhdpi/xxhdpi/xxxhdpi/ic_launcher.png` (48/72/96/144/192, transparency kept, generated with PIL — no new dependency, no flutter_launcher_icons); no adaptive icon exists in the tree. iOS `AppIcon.appiconset` — all 15 files regenerated, composited on opaque navy `#0B132B` (iOS icons must not have transparency); the 1024px icon is upscaled from the 402px source and will look slightly soft — a larger source would fix that. **"ISP 360" wordmark text is untouched everywhere** (display name already ISP 360 from D21); the logo image + wordmark stay together.
- **Native splash:** Android `drawable/launch_background.xml` + `drawable-v21/launch_background.xml` now include a centred `<bitmap android:src="@mipmap/ic_launcher" />`. iOS `LaunchScreen.storyboard` (in `Base.lproj/`) references image "LaunchImage" — the `LaunchImage.imageset` files were 1×1 transparent pixels (placeholders, so the iOS native splash was effectively blank white); regenerated as 3 files (168×185, 336×370, 504×555, fit-contain, transparent).
- **Old file:** `assets/images/malik_fiber_logo.png` (3,715 bytes) LEFT in place — not deleted (snapshot pushes cannot record deletions anyway); now unreferenced except one comment in `branded_header.dart:52`.
- **⚠️ BINARY RULE (for the push):** the snapshot push tool is TEXT-ONLY — NO PNG goes in any manifest. All 24 PNGs below are placed locally so analyze/tests pass, and must be handed to Haider as separate files with the exact paths listed in the D24 handover (see the report). The push will carry only the text changes (asset path references, XML, plist-adjacent code); the PNGs land on his PC by hand.

### D24 — files

- **Created:** `lib/features/closing/models/closing_activation.dart`, `lib/features/closing/data/screenshot_saver.dart`, `lib/features/closing/presentation/closing_success_screen.dart`, `test/closing/closing_activation_test.dart` (10), `test/closing/closing_success_screen_test.dart` (9), `test/connection_requests/request_state_refresh_test.dart` (2), `test/shared/brand_mark_test.dart` (2).
- **Modified:** `lib/features/stage_shared/data/team_stage_completion_repository.dart` (`TeamStageCompletionResult.activation`), `lib/features/survey/presentation/connection_request_providers.dart` (`refreshAfterStageSubmit`), `lib/features/survey/presentation/submit_survey_providers.dart`, `lib/features/installation/presentation/installation_providers.dart`, `lib/features/splicing/presentation/splicing_providers.dart`, `lib/features/stage_shared/presentation/team_stage_detail_screen.dart` (refresh + closing → success screen), `lib/core/router/app_router.dart` (closing success route), `lib/shared/widgets/branded_header.dart` (techtis logo), `lib/features/splash/presentation/splash_screen.dart` (techtis logo, 72dp), `lib/features/installation/presentation/complete_installation_screen.dart` (stale comment), `lib/features/survey/presentation/submit_survey_screen.dart` (stale comment), `android/app/src/main/res/drawable/launch_background.xml` + `drawable-v21/launch_background.xml` (centred launcher bitmap), `lib/features/closing/presentation/closing_success_screen.dart` (copy try/catch — counted under Created).
- **Binaries placed locally (NOT for the manifest — see the handover):** `assets/images/techtis_logo.png`; `android/app/src/main/res/mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/ic_launcher.png`; `ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-{20x20@1x,20x20@2x,20x20@3x,29x29@1x,29x29@2x,29x29@3x,40x40@1x,40x40@2x,40x40@3x,60x60@2x,60x60@3x,76x76@1x,76x76@2x,83.5x83.5@2x,1024x1024@1x}.png`; `ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage{,@2x,@3x}.png`.
- **Untouched:** all models — no `*.freezed.dart` / `*.g.dart` changes, build_runner NOT run. The `connection_request.g.dart` hand-edit at **line 68** (`'item_requests': instance.itemRequests?.map((e) => e.toJson()).toList(),`) verified intact after the work. `pubspec.yaml` / `pubspec.lock` untouched (VM runs `--no-pub`; the PC toolchain resolves `sdk: ^3.9.2`). No new dependency added for anything in D24 (screenshot reuses path_provider + url_launcher from D19).

### D24 — verification (2026-11-27, VM)

- `flutter analyze --no-pub lib` + all touched test files — **0 issues** (final re-run after the finishing-pass comment edits: `flutter analyze --no-pub lib` — **No issues found!**).
- Targeted files before the full run: closing activation 10/10, closing success screen 9/9, request-state refresh 2/2, brand mark 2/2 — **23/23**.
- **Full suite: 525 pass / 1 fail** (baseline 502/1 + 23 new D24 tests = 526 total; zero new failures — the only failure is the pre-existing `test/installation/complete_installation_flow_test.dart` compile failure, imports nonexistent `RequestDetailScreen`, out of scope). The suite's closing tests ran in the 506–525 band.
- Test lessons (kept for future work): `RenderRepaintBoundary.toImage()` is real engine work — it only completes outside the fake async zone, so the screenshot test wraps the wait in `tester.runAsync` (same rule as dart:io file writes on this VM); a `RepaintBoundary` must actually be painted before capture — `ensureVisible` the card first (an unpainted boundary never yields an image, and the call hangs, which also made `pumpAndSettle` time out); `tester.pageBack()` needs a back button on screen — this screen has none by design, so the lock test uses `tester.binding.handlePopRoute()` (the system-back channel) instead; widget tests leave the clipboard channel unmocked — the copy test mocks `SystemChannels.platform` for `Clipboard.setData` (and production `_copy` now catches a clipboard failure); `ensureVisible` before tapping any below-the-fold widget (password reveal / copy / screenshot taps silently missed until then).
- One-line noise observed (not a failure): the full-suite run prints `If ServicesBinding is a custom binding mixin, there must also be a custom binding class...` once at startup; it also appeared in earlier passing runs and no test fails because of it — origin not chased.
- **Not verified on the VM (no phone, no live closing yet):** the real activation payload (the spec's shape has never been seen live — if the backend returns different keys, the lenient parser degrades to a plain success, not a crash); the `radius_synced: false` warning on a real closing; the screenshot save/open on a real phone (temp-dir file + system viewer — no gallery write); the logo on the home screen / native splash / login / app bar; the "next phase shows immediately" behaviour end-to-end against the live server. See phone checks.

### D24 — phone checks (for Haider, after push + build)

1. **Real closing → activation screen:** complete a real closing on the new base → the success screen shows the server message, then the four credentials (PPPoE username, PPPoE password, portal email, portal password) — passwords masked until the eye icon is tapped; each row's copy button copies that value ("… copied" snackbar). If the backend returns no `activation`, the screen still shows a plain success (no crash, no empty card) — report what the server actually returned.
2. **Back lock + Close:** on the success screen, press the phone's system back button (and check there is no app-bar back arrow) → nothing happens, the credentials stay. Tap Close → the closing list opens and the request shows `connected` with NO pull-to-refresh.
3. **Take Screenshot:** tap Take Screenshot → the PNG saves and opens in the viewer; share it onward to the customer from there (WhatsApp / gallery share). Report if the viewer does not open or the image is blank / cropped.
4. **RADIUS warning (if reproducible):** if a closing comes back with RADIUS sync failing, the success screen shows "RADIUS synchronization failed" AND the four credentials stay visible below/above it.
5. **No more manual refresh — every stage:** submit a survey → the list immediately shows the request at its new stage (no pull-to-refresh); same after installation, splicing, verification, and closing. The dashboard counts (especially ONU Authorization / Pending) update the next time the dashboard is opened.
6. **Logo:** the techtis globe shows on the phone home screen / app drawer (launcher icon), on the native splash at app start, in the in-app splash, and in the app bar / dashboard header next to "ISP 360". Login still shows the animated Signal pulse + "ISP 360" (no static logo there, by design — say if you want the globe on login too).
7. D21/D22/D23 phone checks still apply on the same build — see their sections above.

### D25 — dashboard-tile fix batch (2026-11-27, Haider's phone screenshot)

- **Trigger:** Haider's screenshot (2026-11-27 ~13:10 PKT, new D21–D24 build, dark theme, 360dp phone): tiles showed "Connecti..." / 2 Available, "My Tickets" / 0 Open, "Inventory..." / 47 Total, "Waiting..." / 0 Waiting, "ONU Aut..." / 0 Pending. His words: the text is hiding; "2" shows but tapping it opens an empty list ("no connection request") — why is 2 showing; Inventory / Waiting ONUs / ONU Authorization also open the request page; make all tiles as wide as the "+ New request" button.
- **Diagnosis (read from the code, not guessed):** (1) "2" = `team_flows.length` (Installation + Cent-Tech Support) — the tile counted flows while opening the stage-scoped survey list, which is empty because the one live request is `installation_assigned`. Count and list measured different things. (2) Inventory (47), Waiting (0), ONU Auth (0) counts were correct, but no screens existed behind them (the D20 gaps) — all three fell back to the team's request list. (3) Titles truncated because tiles were 85% width: on a 360dp phone the title got only ~79dp (tile = 0.85 × (360−32) ≈ 279dp; minus 24dp tile padding, 32dp icon, gaps, 88dp count column, chevron).

### D25 — tiles full width + titles visible

- **Screen** (`team_dashboard_screen.dart`): the `Center` + `FractionallySizedBox` (widthFactor 0.85) wrapper is gone — tiles are now full ListView content width, same 16dp side margins as the "+ New request" button. Count column min-width **88dp → 76dp** (`BoxConstraints(minWidth: 76)`, `:624`): on a real phone "Available" is ~60dp in Plus Jakarta Sans, so 76 is safe; the old 88 was set for the widget-test fallback font, which is ~2× wider. Title stays **14px**: at 360dp the title gets ~140dp; "ONU Authorization" needs ~124dp, "Connection Flow" ~108dp in Plus Jakarta Sans SemiBold 14px — both render WITHOUT ellipsis. **Known edge (recorded, not designed for):** on a 320dp phone "ONU Authorization" may still ellipsize.

### D25 — Connection Flow: count = all requests, tap = one unfiltered list

- **Data approach — UNFILTERED FETCH (chosen, verified against the real network layer):** `ConnectionRequestNetwork.fetchPage({page, status})` takes an OPTIONAL status, and `connectionRequestsProvider` (`connection_request_providers.dart:27-29`) already calls `fetchPage(page: page)` with NO status — so no new network call was needed and no 5-stage summing. The summed-totals alternative was rejected because the unfiltered endpoint already exists and returns exactly what the tile must count.
- **New provider** `dashboardAllRequestsCountProvider` (`dashboard_tiles_providers.dart:54`): reads page 1 `meta.total` of `connectionRequestsProvider` — the count reads the SAME provider the list screen reads, so the number on the tile and the rows on the screen can never disagree the way the D20 tile did. Label changed "Available" → **"Requests"**.
- **New route** `/requests` (`Routes.allRequests`, `app_router.dart:81,269`): `AllRequestsScreen` (`lib/features/survey/presentation/all_requests_screen.dart`) — a thin `PaginatedRequestListScreen` wrapper, title "Connection Requests", `detailRouteFor: Routes.surveyDetailFor` (taps still route stage-aware per D18). Tile onTap (`team_dashboard_screen.dart:348`) is now always `context.push(Routes.allRequests)`; the pinned "+ New request" button still opens the create form — untouched. `listRoute` is KEPT on the module + screen as team spec (documented in code) but no longer used for navigation.
- **`dashboardTeamFlowCountProvider` KEPT, not deleted:** six test harnesses override it defensively; deleting it means deleting those overrides too — a later cleanup, not this batch.

### D25 — Inventory Items: new catalog screen

- **New screen** `InventoryCatalogScreen` (`lib/features/installation/presentation/inventory_catalog_screen.dart`) + route `/inventory` (`Routes.inventory`, `app_router.dart:84,273`); tile onTap → `Routes.inventory` (`team_dashboard_screen.dart:378`). Reuses `inventoryItemsProvider` (GET /lookups/inventory-items); rows are OpsCard rows showing name + category + stock quantity/unit from the existing `InventoryItem` model (id, name, unit?, category?, stockQuantity?) — no invented fields. Count stays 47 "Total".

### D25 — Waiting ONUs: new global screen

- **New screen** `GlobalWaitingOnusScreen` (`lib/features/onu/presentation/global_waiting_onus_screen.dart`) + route `/waiting-onus` (`Routes.waitingOnusGlobal`, `app_router.dart:87,277`); tile onTap → `Routes.waitingOnusGlobal` (`team_dashboard_screen.dart:395`). Lists all direct OLTs of the resolved sub-branch (`directOltsProvider`) with each OLT's waiting-ONU count (`waitingOnusProvider` per OLT, same per-OLT try/catch → 0 rule as the count provider). Tap an OLT → its waiting rows expand inline via `WaitingOnuRow` with `requestId: null` — read-only, NO authorize buttons there — plus a per-OLT "Refresh from OLT" discovery. Count stays "Waiting".
- **Refactors (to reuse the request-scoped pieces):** `_ScopeGate` → public `SubBranchScopeGate` (`olt_list_screen.dart:70`, reused by the global screen); `_OnuRow` → public `WaitingOnuRow` with nullable `requestId` (`waiting_onu_list_screen.dart`). The new routes are UNGUARDED like the tickets list (data is backend-scoped by token) — no guard scope was changed.

### D25 — ONU Authorization: honest fallback

- **Fallback change** (`team_dashboard_screen.dart:428`): with no first-pending request the tile now opens the **installation-assigned list** — new route `/requests/pending-authorization` (`Routes.pendingAuthorization`, `app_router.dart:92,281`), `PendingAuthorizationListScreen` (`lib/features/installation/presentation/pending_authorization_list_screen.dart`, `installationRequestsProvider`, title "Pending Authorization", `detailRouteFor: Routes.installationDetailFor`) — so 0 Pending opens an empty installation list that honestly says no request awaits authorization, instead of the empty survey list. When a pending request exists, today's behaviour is kept (open its stage-aware detail). Count stays derived from `installationRequestsProvider`.
- **Why NOT `Routes.installationList`:** the D18 stage-aware guard would BOUNCE — `installationList` has `stageAware: false`, so `admitted = team == expectedTeam`; a survey-session user (Umair / Centralized Tech) would bounce to the dashboard = a dead tap. The guard's scope was deliberately NOT changed; the new unguarded route is the fix.

### D25 — refresh wiring

- `_refresh` + D24 `refreshAfterStageSubmit` (`connection_request_providers.dart:99,104-108`) now also invalidate `dashboardAllRequestsCountProvider` + `inventoryItemsProvider` — otherwise the Connection Flow count and the catalog stock would go stale after a stage submit.

### D25 — files

- **Created:** `lib/features/survey/presentation/all_requests_screen.dart`, `lib/features/installation/presentation/inventory_catalog_screen.dart`, `lib/features/onu/presentation/global_waiting_onus_screen.dart`, `lib/features/installation/presentation/pending_authorization_list_screen.dart`, `test/dashboard/inventory_catalog_test.dart` (3), `test/dashboard/global_waiting_onus_test.dart` (4).
- **Modified:** `lib/shared/widgets/team_dashboard_screen.dart` (full-width tiles, count column 76, all four tile destinations + labels), `lib/features/dashboard/presentation/dashboard_tiles_providers.dart` (`dashboardAllRequestsCountProvider`; `dashboardTeamFlowCountProvider` kept), `lib/core/router/app_router.dart` (4 new routes), `lib/features/onu/presentation/olt_list_screen.dart` (`SubBranchScopeGate` public), `lib/features/onu/presentation/waiting_onu_list_screen.dart` (`WaitingOnuRow` public, nullable `requestId`), `lib/features/survey/presentation/connection_request_providers.dart` (refresh invalidations), `test/dashboard/dashboard_tiles_test.dart` (see verification), `test/installation/installation_routing_test.dart`, `test/routing/stage_detail_routing_test.dart`, `test/survey/survey_flow_test.dart` (see verification — 4 follow-on fixes in old tests).
- **Untouched:** all models — no `*.freezed.dart` / `*.g.dart` changes, build_runner NOT run. The `connection_request.g.dart` hand-edit at **line 68** (`'item_requests': instance.itemRequests?.map((e) => e.toJson()).toList(),`) verified intact after the work. `pubspec.yaml` / `pubspec.lock` / `android/` untouched (VM runs `--no-pub`; the PC toolchain resolves `sdk: ^3.9.2`).

### D25 — verification (2026-11-27, VM)

- `flutter analyze --no-pub lib` + all touched test files — **0 issues**.
- Targeted dashboard tests: **30/30 pass** (23 dashboard_tiles + 3 catalog + 4 global waiting).
- **Full suite, first run: 530 pass / 5 fail** (535 total = 526 baseline + 9 new D25 tests) — 4 unexpected failures, all D25 follow-on breaks in OLD tests that navigated from the dashboard via the old tile destinations (not app bugs), fixed test-only:
  1. `test/installation/installation_routing_test.dart` ("Connection Flow tile loads the status-filtered installation queue") — expected the old title `Requests` and `lastStatus == installationAssigned`. Renamed to "Connection Flow tile loads the all-requests list (D25)": expects title "Connection Requests" + the request number + `lastStatus` is null (unfiltered fetch sends no status).
  2. `test/routing/stage_detail_routing_test.dart` ("survey-stage request still opens the Survey detail") — reached the list via the Inventory Items tile, which now opens the catalog. Now taps "Connection Flow" (all-requests list) instead.
  3. `test/survey/survey_flow_test.dart` ("full survey flow: dashboard → detail → route → submit") — same navigation change: Inventory Items → Connection Flow.
  4. `test/survey/survey_flow_test.dart` ("route screen shows a friendly message when location is denied") — same navigation change: Inventory Items → Connection Flow.
- The three fixed files re-run: **17/17 pass**.
- **Full suite, re-run after the fixes: 534 pass / 1 fail** (535 total = 526 baseline + 9 new D25 tests; zero new failures — the only failure is the pre-existing `test/installation/complete_installation_flow_test.dart` compile failure, imports nonexistent `RequestDetailScreen`, out of scope).
- Test lessons (kept for future work): the widget-test fallback font is ~2× wider than Plus Jakarta Sans — a 360dp pump WILL still ellipsize even when the phone is fine, so do NOT claim a 360dp test proves phone fit; layout math is asserted at 768dp (`didExceedMaxLines` titles test) and the phone check stays open. A new unguarded route is the right fix when the stage-aware guard would bounce a cross-team tap — do not widen the guard's scope to make a tile work.
- **Not verified on the VM (no phone):** full titles at 360dp, real counts, each tile's destination on the phone, the live request appearing in the all-requests list. See phone checks.

### D25 — phone checks (for Haider, after push + build)

1. **Titles:** on the 360dp phone, all five tile titles render WHOLE — "Connection Flow" and "ONU Authorization" with nothing hidden ("Connecti..." / "ONU Aut..." must be gone). Report if anything still truncates.
2. **Connection Flow:** the count equals the real all-requests total (not 2 flows); tap it → ONE list showing the live request (the `installation_assigned` one must appear — no more empty list while the tile shows a number). "+ New request" still opens the form.
3. **Inventory Items:** tap → catalog screen with 47 rows (name + category + stock). Not the request list.
4. **Waiting ONUs:** tap → global screen (Wah OLT + its waiting count); tap the OLT → its waiting rows expand, read-only (no authorize buttons there); "Refresh from OLT" re-discovers.
5. **ONU Authorization:** with 0 pending → the pending-authorization list (honest empty, installation queue); with a pending request → its stage-aware detail (same as before).
6. D21/D22/D23/D24 phone checks still apply on the same build — see their sections above.

---

## D26 — Mobile Customer Payment and Receipt API (collector + customer portal)

Haider (2026-12-02 22:38 PKT) pasted the "Mobile Customer Payment and Receipt
API" spec (base `/api/mobile`, Bearer token required; collector endpoints also
require an active employee with the `field_payment.collect` permission) and
said: "Ye check karo implemented hay k nhi agr nhi hay to kar do isko
implement" — check if it is implemented, and if not, implement it. Luna's
audit found **zero** implementation in the app (no `field-payments` / `collect`
/ `receipt` / customer-portal refs in `lib/`), while the backend was already
live with real data (see "Live facts" below). Haider approved BOTH halves
(2026-12-02 22:45 PKT, "Dono banao — collector + customer portal bhi").

### Live facts (verified by Luna 2026-12-02, new base, survey test account)

- `GET /field-payments/home` → 200. `data.custody_minor: 352500`,
  `custody_display: "PKR 3,525.00"`, `currency: "PKR"`, `recent_requests: [{id:
  "fce8a601-877a-4ccd-8f2a-abd3ffbf7a04", customer_name: "Bilal Mehmood",
  customer_number: "2026-0012", invoice_number: "INV-00012", amount_minor:
  352500, amount_display: "3,525.00", method: "CASH", status: "APPROVED",
  receipt_number: "REC-LIFVW0ESTH", custody_status: "HELD_BY_EMPLOYEE",
  rejection_reason: null, created_at: "2026-09-16T03:59:23.000000Z"}]`.
- `GET /field-payments/customers/search?q=2026-0012` → 200. Customer Bilal
  Mehmood (`id: ed177d5a-d96f-469b-9144-42e04da2987d`, phone 0321-7945638,
  address "House 45, Street 21, F-10/1, Islamabad", area F-10, status
  ACTIVE) + **3 UNPAID invoices** (INV-000018 / INV-000024 / INV-000029, each
  `total_minor: 350000`, `balance_minor: 350000`, `amount_display:
  "3,500.00"`, due 2026-10-08 / 2026-11-08 / 2026-12-08). `q=03070000001`
  → 200 `{message: "No customer was found.", data: null}`.
- `GET /field-payments/requests?per_page=20` → 200, same row shape as
  `home.recent_requests`, plus `meta: {current_page, per_page, ...}`.
- `POST /field-payments/collect` — **never called live** (a write; would
  create a real pending collection). Spec: `{customer_id, invoice_id,
  amount, method, notes}`; methods CASH, BANK_TRANSFER, CARD, EASYPAISA,
  JAZZCASH, OTHER; amount cannot exceed the invoice balance; creates a
  **PENDING** collection request (`PENDING_ACCOUNT_APPROVAL`) — it does NOT
  mark the invoice paid; the receipt number is generated only at Accounts
  approval, never at collection. The response is parsed leniently (shape
  never seen live).
- `POST /customer/login` — empty-body probe → 422 requiring email +
  password. Success shape untested (no customer credentials exist); parsed
  leniently, token at the top level like the employee login. The customer
  email looks like a generated portal address (e.g.
  `2026-0012@malik-it-services.portal.local`).
- `GET /customer/portal` with an **employee** token → **403** ("This token
  is not linked to a customer profile."). Route exists; needs the customer
  token. Spec shape: `{latest_invoice, latest_payment, recent_payments}`;
  each payment carries `receipt_number`, `reference`, `amount_minor`,
  `method`, `status`, `received_at`, allocated invoices. Parsed leniently.
- The spec's auth line says `POST /mobile/login` — a spec typo; the real
  path is `/api/mobile/login` (the app base already includes `/api/mobile`).
  Relative `Endpoints` constants are used throughout.
- The survey account HAS `field_payment.collect` + `menu:employee.
  field-payments.index` in its 15 live permissions (from `GET /me`
  top-level `permissions`). `GET /me` returns `permissions` at the top
  level, so the gate can be refreshed from `/me`, not just login.

### A. Collector (employee side)

- **Dashboard tile "Field Payments"** — full-width like the D25 tiles,
  teal accent, count = custody in whole rupees, label "Rs in custody".
  Visible **ONLY** when the session permissions contain
  `field_payment.collect` (gate: `canCollectFieldPaymentsProvider`, which
  reads the stored permission list — persisted at login from
  `response.permissions` and refreshed from `GET /me` top-level
  `permissions` on boot; stored under `employee.permissions` in secure
  storage, wiped on logout/401 with the rest of the employee keys). Without
  the permission the tile does not exist at all — never a dead tile.
  The tile is a separate `_FieldPaymentsTile` ConsumerWidget, so the home
  endpoint is only called when the gate admits it.
- **Field Payments home** (`/field-payments`): custody hero card
  (server `custody_display` where present, else `formatMinorPrice`) +
  recent collection requests (status chips, receipt only when present) +
  pinned "Collect a payment" primary (Rule 12) + "View all requests".
- **Customer search** (`/field-payments/search`): one search field (hint:
  customer number, national ID or phone), search-on-button-tap only.
  Result: customer card (name, number, phone, area, address, status) +
  **payable invoices only** (UNPAID / PARTIALLY_PAID / OVERDUE — a PAID
  invoice is parsed but never offered). No match → the honest empty state
  ("No customer was found. Check the number and try again.").
- **Collect form** (`/field-payments/collect`): invoice picker (payable
  only), amount field in PKR, method dropdown (6 methods, default CASH),
  optional notes. **Client-side validation BEFORE any network call**
  (`CollectValidation.validate`): amount > 0, ≤ the selected invoice's
  `balance_minor` (error names the balance, e.g. "Amount cannot be more
  than the invoice balance (Rs 3,500)."), invoice + method required; an
  invoice with no balance skips the max check (the server enforces it).
  Submit → `POST /collect` with exactly `{customer_id, invoice_id, amount,
  method, notes}` (amount sent as a number, e.g. `1500.0`). Double-submit
  guard (D23 pattern): a second submit while one is in flight fires no
  second POST. On success the screen shows the **honest pending state**
  ("Payment submitted" / "Pending Accounts approval — the receipt is
  generated after approval"), never "paid", with "View requests" (primary)
  + "Collect another payment". After submit the controller invalidates the
  home + requests + custody providers (D24 `refreshAfterStageSubmit`
  pattern — same idea, applied in the collect controller itself).
- **Collection requests list** (`/field-payments/requests`): page 1, 20
  rows (the spec's own `per_page`), pull-to-refresh; status chips
  (PENDING / APPROVED / REJECTED), receipt number only when present,
  rejection reason only when present.

### B. Customer portal

- **Customer login** (`/customer-login`) — a link "Customer login? Sign in
  here" under the scanner link on the staff login screen. Follows the
  SCANNER-login precedent exactly: separate screen (Rule 14 family mirror
  of the scanner login, hint `2026-0012@malik-it-services.portal.local`),
  separate session keys `customer.*` (token, tokenType, expiresAt,
  customerId, customerName, customerNumber) in secure storage, scoped
  logout that clears **only** the customer keys and never touches the
  employee token. **Customer login NEVER overwrites the employee token**
  (repository test proves it). Silent restore where the API allows: there
  is no customer `/me` endpoint, so restore is token-presence based and
  the portal fetch is the live proof — a 401 there means "session expired,
  sign in again". **Customer logout is local-only** — the spec has NO
  customer logout endpoint.
- **Router** (`app_router.dart`): mirrors the scanner redirect-branch
  pattern (`onScannerLogin` always returns `null`). `onCustomerLogin`
  always returns `null`; the customer login screen itself gates via
  restore. A customer session → the customer portal and never the employee
  dashboard; an employee session is unaffected (portal with an employee
  session redirects to customer login; dashboard with a customer-only
  session redirects to the portal). Employee routes with no employee
  session still redirect to the scanner home / customer portal as before;
  the customer login screen stays reachable with an employee session (so a
  customer can sign in on a shared device without the employee logging
  out).
- **Customer portal** (`/customer/portal`): header (customer name •
  number), latest invoice card (number, status, total, balance, due date),
  latest payment + receipt card (receipt number as the hero line,
  reference, method, status, received date, "Applied to: INV-…" lines),
  recent payments list with allocated invoices. Empty states are honest
  ("No invoice yet.", "No payment yet."). Logout icon + confirm dialog.
- **Money:** server display strings where present (`custody_display`,
  `amount_display`), else `formatMinorPrice` ("Rs X,XXX", no decimals) —
  the existing app convention.
- **Customer token plumbing:** `ApiClient.customer` factory + a
  `CustomerAuthInterceptor` that reads `customer.token` and, on 401,
  clears **only** the customer session (never the employee one).

### Files created

- `lib/models/field_payment.dart` — hand-written lenient models (no
  codegen): `FieldPaymentCustomer`, `PayableInvoice` (`isPayable`,
  `displayBalance`), `CollectionRequest`, `FieldPaymentsHome`
  (`custodyRupees`, `displayCustody`), `CustomerSearchResult`
  (`payableInvoices`), `CollectionRequestsPage`, `CustomerPayment`,
  `CustomerAllocatedInvoice`, `CustomerPortal`, `CustomerLoginResponse`,
  `CollectPaymentResult`, `CollectValidation.validate`,
  `CollectPaymentMethod` (6 constants + labels).
- `lib/features/field_payments/data/field_payments_network.dart` — Dio
  network interface + impl on the employee `ApiClient`.
- `lib/features/field_payments/data/field_payments_repository.dart` —
  `FieldPaymentsRepository` + `FieldPaymentsRepositoryImpl`.
- `lib/features/field_payments/data/customer_portal_network.dart` —
  customer login + portal fetch on the customer `ApiClient`.
- `lib/features/field_payments/data/customer_portal_repository.dart` —
  `CustomerPortalRepository` (login saves `customer.*` keys, token-presence
  restore, local-only logout).
- `lib/features/field_payments/presentation/field_payments_providers.dart`
  — home/search/invoices/requests providers, `canCollectFieldPaymentsProvider`
  gate, `fieldPaymentsCustodyProvider` (tile count, whole rupees),
  `CollectController` (D23 double-submit guard + `CollectValidation` +
  post-submit invalidation).
- `lib/features/field_payments/presentation/customer_portal_providers.dart`
  — customer `ApiClient`/network/repository providers,
  `CustomerAuthController` (D1 logout dance), `customerSessionProvider`,
  `customerPortalProvider`.
- `lib/features/field_payments/presentation/field_payments_home_screen.dart`
  — custody hero + recent collections + pinned collect primary.
- `lib/features/field_payments/presentation/customer_search_screen.dart` —
  search + customer card + payable invoices.
- `lib/features/field_payments/presentation/collect_payment_screen.dart` —
  invoice picker, amount PKR, method dropdown, notes, validation error
  banner, honest pending success view.
- `lib/features/field_payments/presentation/collection_requests_screen.dart`
  — page 1, 20 rows, status chips, receipt/rejection only when present.
- `lib/features/field_payments/presentation/customer_login_screen.dart` —
  Rule 14 family mirror of the scanner login; `_tryRestore` → portal.
- `lib/features/field_payments/presentation/customer_portal_screen.dart` —
  latest invoice / latest payment + receipt / recent payments.
- `test/field_payments/field_payment_models_test.dart` — 12 tests, real
  live fixtures (home custody 352500 / REC-LIFVW0ESTH, Bilal Mehmood + 3
  UNPAID invoices, no-match, PAID-not-payable, requests page, portal spec
  shape, customer-login token parse, collect pending result).
- `test/field_payments/collect_validation_test.dart` — 12 tests
  (`CollectValidation`: over-balance blocked with "Rs 3,500" in the error,
  exact balance allowed, zero/negative/missing blocked, no-balance skips
  the max check; `CollectController` with a fake network: 0 calls on
  invalid input, exactly 1 POST with the spec body on valid input, success
  state is pending, double-submit guard).
- `test/field_payments/permission_gate_test.dart` — 4 tests (tile shows
  with custody 3525 when permitted, hidden when not, tap opens the
  collector home, gate reads the stored permission list).
- `test/field_payments/customer_routing_test.dart` — 10 tests (router:
  no session → portal redirects to staff login; customer session → portal
  renders, never the dashboard; employee session → portal redirects to
  customer login; customer-only → dashboard redirects to the portal;
  customer login reachable with an employee session; staff-login link
  reaches the customer form; repository: login never overwrites the
  employee token, login with no employee session, no-token response
  throws, customer logout clears only the customer keys).
- `test/field_payments/field_payments_screens_test.dart` — 5 tests (home
  renders custody + requests, pending shows no receipt; search shows the
  customer + payable invoices only and the honest no-match message;
  requests list shows status chips + receipt + rejection reason; portal
  shows latest invoice/payment/receipt).

### Files modified

- `lib/core/constants/app_constants.dart` — `Endpoints`: `fieldPaymentsHome`,
  `fieldPaymentsSearch`, `fieldPaymentsCustomerInvoices`,
  `fieldPaymentsCollect`, `fieldPaymentsRequests`, `customerLogin`,
  `customerPortal`.
- `lib/core/network/api_client.dart` — `ApiClient.customer` factory +
  `CustomerAuthInterceptor` (reads `customer.token`; 401 → clears only
  the customer session).
- `lib/core/storage/secure_storage.dart` — new `employee.permissions` key
  (JSON list) in `_employeeKeys`; new `customer.*` keys +
  `saveCustomerSession` / `getCustomerToken*` / `isCustomerLoggedIn` /
  `hasExpiredCustomerToken` / `verifyCustomerSessionPersistence` /
  `clearCustomerSession`.
- `lib/features/auth/data/auth_repository.dart` — persists
  `response.permissions` in `_saveSession`; refreshes permissions from
  `/me` top-level `permissions` in `fetchMeAndRefreshSession`.
- `lib/core/router/app_router.dart` — routes `customerLogin`
  (`/customer-login`), `customerPortal` (`/customer/portal`),
  `fieldPaymentsHome` (`/field-payments`), `fieldPaymentsSearch`
  (`/field-payments/search`), `collectPayment` (`/field-payments/collect`,
  null-extra fallback error view), `collectionRequests`
  (`/field-payments/requests`); redirect branches for the customer session
  (see "Router" above).
- `lib/features/auth/presentation/login_screen.dart` — "Customer login?
  Sign in here" link under the scanner link.
- `lib/shared/widgets/team_dashboard_screen.dart` — Field Payments tile
  after ONU Authorization, gated on
  `canCollectFieldPaymentsProvider.valueOrNull == true`, teal `_TileStyle`
  (0xFF0D9488 / 0xFF2DD4BF), count = custody rupees, label "Rs in
  custody"; `_refresh` also invalidates home/requests/custody providers;
  doc comments updated to six tiles.

### Verification (VM, 2026-12-02)

- `flutter analyze --no-pub lib` — **No issues found**.
- New D26 tests — **43 pass / 0 fail** (`test/field_payments/`, 5 files).
- Full suite `flutter test --no-pub` — **577 pass / 1 fail** (D25 baseline
  534 + 43 new; the 1 fail is the pre-existing
  `test/installation/complete_installation_flow_test.dart` compile failure
  — imports nonexistent `RequestDetailScreen`; untouched, re-confirmed by
  running it alone: `+0 -1`).
- `lib/models/connection_request.g.dart` line 68 hand-edit intact:
  `'item_requests': instance.itemRequests?.map((e) => e.toJson()).toList(),`
- Untouched: pubspec.yaml / pubspec.lock, android/, ios/, all
  `.freezed.dart` / `.g.dart` (no build_runner run, no codegen), the
  base URL (already `https://ttsn.onlinecer.com/api/mobile`).

### Known limits (honest, by design)

- Collection requests list is **page 1 only** (20 rows — the spec's own
  `per_page`); no pagination yet.
- Customer logout is **local-only** (no customer logout endpoint in the
  spec); customer restore is token-presence based (no customer `/me`
  endpoint — the portal fetch is the live proof).
- `POST /collect` and customer login + portal **response shapes were never
  seen live** (write / no customer credentials) — parsed leniently; if the
  backend returns different keys, the screens degrade to empty states,
  never a crash.
- The dashboard tile gate reads the **stored** permission list; a
  permission granted server-side after login appears after an app restart
  (boot `GET /me` refresh), not instantly.

### D26 — phone checks (for Haider, after push + build)

1. **Collector tile:** as the survey account (has `field_payment.collect`)
   the dashboard shows a sixth tile "Field Payments" with the custody
   count (live: 3525, "Rs in custody"); as an account WITHOUT the
   permission the tile must not appear at all.
2. **Field Payments home:** custody card shows "PKR 3,525.00"; recent
   requests show Bilal Mehmood / INV-00012 / Approved / receipt
   REC-LIFVW0ESTH.
3. **Search:** search `2026-0012` → Bilal Mehmood + 3 UNPAID invoices
   (INV-000018/24/29, balance 3,500.00 each); tap one → collect form.
   Search a wrong number → "No customer was found."
4. **Real collect (new base):** collect PKR 1,500 on INV-000018 with
   method CASH → the screen must say **"Pending Accounts approval"**,
   NOT paid; the amount must be ≤ the balance (try over-balance first —
   it must be blocked in the app before any network call); after Accounts
   approves, the receipt number must appear in the requests list.
5. **Customer login + portal:** sign in with a real customer account
   (portal email + password) → the portal shows the latest invoice,
   latest payment + receipt (receipt number, reference, method, status,
   received date), recent payments with allocated invoices. The employee
   session must still work afterwards (customer login must not log the
   employee out).
6. D21–D25 phone checks still apply on the same build — see their sections
  above.

## D27 — Remove customer login + customer portal (collector flow stays)

Haider (2026-12-02 23:33 PKT) asked the backend developer, who said there
is **no customer login and no customer dashboard**. The real feature is
only: search by customer number → show the pending bill. That is the
collector flow D26 already built (Field Payments tile → search → customer
+ payable invoices), so nothing new is needed for it. Haider decided
(2026-12-02 ~23:34 PKT): **remove the customer login/portal from the
app**. The D26 customer half was built on the pasted spec's word; the
backend developer is the authority on what the backend does, and an
unusable login in the app would be a dead button that always fails.

Note on the live evidence: the `/customer/login` route does answer (an
empty-body probe returned 422 requiring email + password), so the route
exists — but no customer account exists to prove a successful login, and
the backend developer says the feature does not exist. The removal stands
regardless of the route answering.

### What was removed (customer half only)

- **6 files deleted:** `lib/features/field_payments/data/customer_portal_network.dart`,
  `lib/features/field_payments/data/customer_portal_repository.dart`,
  `lib/features/field_payments/presentation/customer_login_screen.dart`,
  `lib/features/field_payments/presentation/customer_portal_screen.dart`,
  `lib/features/field_payments/presentation/customer_portal_providers.dart`,
  `test/field_payments/customer_routing_test.dart`.
- `lib/core/router/app_router.dart`: the 2 customer routes
  (`/customer-login`, `/customer/portal`) and the customer redirect
  branches (`onCustomerLogin`, `onCustomerPortal`, `customerLoggedIn`)
  are gone. The redirect is back to two sessions only (employee +
  scanner): no session → only the two login screens; staff login with a
  session → that session's home; scanner home without a scanner session
  → dashboard (employee) or login. The 4 collector routes are untouched.
- `lib/features/auth/presentation/login_screen.dart`: the "Customer
  login? Sign in here" link is gone. Staff login + the "Device scanner?
  Sign in here" link are untouched.
- `lib/core/network/api_client.dart`: `ApiClient.customer` factory +
  `CustomerAuthInterceptor` removed (verified by grep: nothing else
  used them).
- `lib/core/storage/secure_storage.dart`: the `customer.*` keys
  (`_kCustomerToken`, `_kCustomerTokenType`, `_kCustomerExpiresAt`,
  `_kCustomerId`, `_kCustomerName`, `_kCustomerNumber`), the
  `_customerKeys` list, and the whole customer-session section
  (`saveCustomerSession`, `getCustomerToken*`, `hasExpiredCustomerToken`,
  `isCustomerLoggedIn`, `verifyCustomerSessionPersistence`,
  `clearCustomerSession`) removed. The employee `_employeeKeys` list and
  the scanner session are untouched.
- `lib/core/constants/app_constants.dart`: the 2 customer endpoints
  (`/customer/login`, `/customer/portal`) removed. All field-payments
  endpoints stay.
- `lib/models/field_payment.dart`: `CustomerPortal`, `CustomerPayment`,
  `CustomerAllocatedInvoice`, `CustomerLoginResponse` removed. Kept:
  `FieldPaymentCustomer`, `PayableInvoice`, `CollectionRequest`,
  `FieldPaymentsHome`, `CustomerSearchResult`, `CollectionRequestsPage`,
  `CollectPaymentResult`, `CollectValidation`, `CollectPaymentMethod`.
- Tests: `CustomerPortal` + `CustomerLoginResponse` groups (4 tests) and
  the `_portalMap` fixture removed from
  `test/field_payments/field_payment_models_test.dart`; the
  `CustomerPortalScreen` group (1 test) and the `_portal` fixture
  removed from `test/field_payments/field_payments_screens_test.dart`.
  All collector tests stay (models, collect validation, permission gate,
  collector screens).

### What stays (collector flow — the feature Haider actually wants)

The "Field Payments" dashboard tile + `field_payment.collect`
permission gate, home (custody), customer search, collect form +
validation, requests list, permissions persist/refresh in
`auth_repository.dart`, all field-payments endpoints/providers. The
D26 phone checks 1–4 still apply; **D26 phone check 5 (customer login +
portal) is VOID** — there is no customer login to test anymore.

### Orphan files on the remote branch (PC must delete after pull)

Snapshot pushes cannot record deletions, so the 6 deleted files will
stay as orphans on `feature/kit-navy-redesign` (harmless: nothing
imports them; the APK build does not compile `test/` files). After
pulling the D27 tip, delete them on the PC:

```powershell
Remove-Item lib/features/field_payments/data/customer_portal_network.dart, lib/features/field_payments/data/customer_portal_repository.dart, lib/features/field_payments/presentation/customer_login_screen.dart, lib/features/field_payments/presentation/customer_portal_screen.dart, lib/features/field_payments/presentation/customer_portal_providers.dart, test/field_payments/customer_routing_test.dart
```

(Same pattern as the D23 `login_loading.json` deletion and the push-3
orphan note.)

### Verification

- `flutter analyze --no-pub lib test/field_payments/` → No issues found.
- `test/field_payments/` → 28 pass / 0 fail (D26 had 43; exactly the 15
  removed customer tests are gone: 10 routing + 4 models + 1 screen).
- Full suite → 562 pass / 1 fail (D26 baseline 577 − 15 removed
  customer tests). The 1 fail is the pre-existing
  `test/installation/complete_installation_flow_test.dart` compile
  failure — file untouched.
- Grep: zero `CustomerPortal` / `CustomerPayment` /
  `CustomerAllocatedInvoice` / `CustomerLoginResponse` / `CustomerSession`
  / `customerSessionProvider` / `customerPortalProvider` /
  `ApiClient.customer` / `CustomerAuthInterceptor` / `isCustomerLoggedIn`
  / `clearCustomerSession` / `saveCustomerSession` / `getCustomerToken` /
  `Routes.customerLogin` / `Routes.customerPortal` / `/customer/` refs in
  `lib/` or `test/field_payments/`. The word "customer" remains only
  inside the collector flow itself (`FieldPaymentCustomer`, customer
  search, customer number) and the pre-existing domain usage (customer
  name/number on requests, tickets, closing) — all untouched.
- `lib/models/connection_request.g.dart` line 68 hand-edit intact.
- No codegen, no build_runner run, no pubspec.yaml/lock changes, no new
  dependencies, no android/ios edits.

### D27 — phone checks (for Haider, after push + build)

1. **Staff login screen has NO "Customer login" link** — only the
   employee form + "Device scanner? Sign in here".
2. **Collector flow still works end to end:** dashboard shows the
   "Field Payments" tile (survey account, custody 3525); search
   `2026-0012` → Bilal Mehmood + 3 UNPAID invoices; real collect PKR
   1,500 on INV-000018, CASH → "Pending Accounts approval"; requests
   list shows the request with its status.
3. D21–D26 phone checks (except void D26 check 5) still apply on the
   same build.

## D28 — "Total wire used (m)" is typeable, not − / + only

Haider (2026-12-03 ~06:40 PKT): in the forms, the wire-used value could
only be changed with the − / + buttons — it could not be typed. Fix it,
then push together with D27.

### What changed

- `lib/shared/widgets/ops_widgets.dart` — `WireStepper` is no longer
  display-only. The middle is now a real `TextField` bound to a
  controller passed in from the screen (the old `value` param is gone;
  the screen already owned a `TextEditingController`, so nothing about
  state ownership changed). The look is unchanged: same bordered
  container, same 48px − / + buttons, same unit label under the field,
  same `dataLg` mono styling for the typed text; an empty field shows a
  `0` hint (the old display showed `0` when empty).
  - Keyboard: numeric with decimal
    (`TextInputType.numberWithOptions(decimal: true)`).
  - New private `_DecimalInputFormatter`: digits + a single decimal
    point only. An invalid edit (letters, a second dot, a minus) is
    rejected by keeping the previous value — deliberately NOT a plain
    `FilteringTextInputFormatter.allow` with an anchored pattern, which
    would wipe the field on a rejected keystroke.
  - Tapping the field opens the keyboard; typing updates the same
    controller the submit path reads, so − / + step from the typed value.
- `lib/features/installation/presentation/complete_installation_screen.dart`
  — the call site now passes `controller: _wireController` and an
  `onChanged` that clears the inline `_wireError` while typing. The
  submit path is UNCHANGED: it already validated the wire value
  (`'Enter a valid amount (0 or more)'` when the text is non-empty but
  unparseable or negative, and submit is blocked while that error is
  set), and `_wireValue()` still degrades to 0. − / + behaviour is
  byte-identical (step 1, floor at empty, clears the error).
- `WireStepper` is used in exactly one place (the installation form);
  `InventoryStepperRow` (item quantities) was deliberately NOT touched
  — Haider asked only about wire used.

### Verification

- `flutter analyze --no-pub lib test/installation/wire_stepper_test.dart`
  → No issues found.
- New `test/installation/wire_stepper_test.dart` — 4 tests, all pass:
  typing `25.5` keeps it in the field and `num.tryParse` on the same
  controller text reads 25.5 (what submit sends); + steps `25.5` → `26.5`
  and − back to `25.5`, with the floor at empty below zero; `abc` is
  rejected (field stays empty) and `25.5.5` keeps the previous `25.5`;
  empty field shows the `0` hint + `METERS` label.
- Full suite → **566 pass / 1 fail** (562 baseline + 4 new D28 tests).
  The 1 fail is the pre-existing
  `test/installation/complete_installation_flow_test.dart` compile
  failure — file untouched.
- `lib/models/connection_request.g.dart` line 68 hand-edit intact.
- No codegen, no build_runner run, no pubspec.yaml/lock changes, no new
  dependencies, no android/ios edits.

### D28 — phone check (for Haider, after push + build)

1. Installation form → "Total wire used (m)": tap the middle field,
   type `25.5` — it stays. Tap + → `26.5`; tap − → `25.5`. Submit
   sends the typed value (no 422, no wrong number).
2. Type letters in the field — they must not appear.
