# MedSentry Terms Acceptance Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Require users to accept the current Terms and Conditions before MedSentry access and provide clearly marked draft wording for RHU review.

**Architecture:** Add a versioned terms document and account-keyed acceptance records to the existing encrypted `SimpleDatabase` preference store. Gate every login method and restored session before protected routes are available; keep acceptance local so first-time acknowledgement remains available offline.

**Tech Stack:** Flutter/Dart, Riverpod, GoRouter, existing encrypted `SimpleDatabase`, Flutter widget tests.

**Spec:** `docs/superpowers/specs/2026-11-28-medsentry-panel-checklist-design.md` (Stage 1)

## Global Constraints

- Stage 1 is the Terms and Conditions gate and its review-only Terms/Privacy draft; all other supplied checklist items remain later stages rather than being dropped.
- Draft wording and layouts are not legal advice or institutional approval.
- Do not imply that draft wording is institutionally approved.
- The draft policy may be used for review and panel demonstration only; production use requires partner-RHU approval and replacement of the draft version and copy.
- Acceptance is per account and policy version; require acceptance again when the version changes.
- Acceptance records live in the encrypted store on each device; a user must accept on another device the first time they sign in there.
- Preserve existing user changes and avoid unrelated refactors.
- Local-first flows must remain usable offline when the user has locally accepted the current policy.

## Review Focus

- An account with no acceptance must not reach a protected route through password, OTP, PIN, or biometrics; cover each entry path in the login acceptance widget tests.
- A returning account with a current-version acceptance must not be forced to accept again; cover local-store reload and login behavior in `terms_acceptance_test.dart` and `login_screen_mobile_test.dart`.
- A new policy version must invalidate only the matching account's prior acceptance; cover version and account isolation in `terms_acceptance_test.dart`.
- A restored session must not bypass the gate, and declining must not leave the user in protected content; cover both in `terms_route_test.dart`.
- A local persistence failure must not look like successful acceptance; cover service error propagation and blocked navigation in the acceptance widget tests.

---

## File Structure

- Create `lib/src/services/terms_document.dart` — immutable current policy version, draft status, title, and readable section content used by the app.
- Create `lib/src/services/terms_acceptance_service.dart` — checks and records acceptance for a user ID and current policy version.
- Create `lib/src/widgets/terms_document_view.dart` — shared, scrollable presentation of the policy sections and draft warning.
- Modify `lib/src/database/simple_database.dart` — durable read/write helpers for user-and-version acceptance metadata in its existing encrypted preferences store.
- Modify `lib/src/providers/providers.dart` — expose the acceptance service using the existing database provider.
- Modify `lib/src/screens/login_screen.dart` — show the policy and require acceptance before password, PIN, biometric, or OTP login can begin; persist acceptance for the authenticated account before completing sign-in.
- Modify `lib/src/routing/app_router.dart` — redirect a restored/current user lacking the current acceptance to the Terms route before any protected screen; add the route.
- Create `lib/src/screens/terms_acceptance_screen.dart` — render the draft policy, collect explicit acknowledgement, retry persistence failures, and allow refusal by logging out.
- Create `docs/rhu-materials/draft-terms-and-privacy-notice.md` — human-readable review copy, labeled as a draft with approval placeholders.
- Create `test/terms_acceptance_test.dart` — persistence and version/account isolation tests.
- Modify `test/login_screen_mobile_test.dart` — cover the login gate while retaining existing layout assertions.
- Create `test/terms_route_test.dart` — cover restored-session redirects, acceptance, and refusal.

## Task 1: Versioned Policy and Durable Acceptance Record

**Files:**
- Create: `lib/src/services/terms_document.dart`
- Create: `lib/src/services/terms_acceptance_service.dart`
- Create: `lib/src/widgets/terms_document_view.dart`
- Modify: `lib/src/database/simple_database.dart`
- Modify: `lib/src/providers/providers.dart`
- Create: `docs/rhu-materials/draft-terms-and-privacy-notice.md`
- Test: `test/terms_acceptance_test.dart`

**Interfaces:**
- `TermsDocument.currentVersion` is the exact current version string `draft-2026-11-28-v1`.
- `TermsDocument.sections` exposes ordered titled sections and body text; the rendered copy and the markdown review copy must both be labeled “Draft for RHU review — not approved.”
- `TermsDocumentView` renders all sections in order and has no acceptance side effect; viewing text alone never counts as agreement.
- `TermsAcceptanceService.hasAcceptedCurrent(String userId) -> Future<bool>` checks only the account and `TermsDocument.currentVersion`.
- `TermsAcceptanceService.hasAcceptedCurrentForEmail(String email) -> Future<bool>` resolves a locally known account by normalized email and checks its current version; unknown accounts return `false`, requiring explicit acknowledgement before credentials are submitted.
- `TermsAcceptanceService(SimpleDatabase db, {String policyVersion = TermsDocument.currentVersion})` allows tests to verify that an account accepted under an older version must re-accept.
- `TermsAcceptanceService.recordAcceptance(String userId) -> Future<void>` stores the current version.
- `SimpleDatabase.getAcceptedTermsVersion(String userId) -> Future<String?>` and `SimpleDatabase.setAcceptedTermsVersion(String userId, String version) -> Future<void>` persist the latest accepted version in `_preferences`, keyed by account ID.
- `termsAcceptanceServiceProvider` constructs the service from `databaseProvider`.

- [ ] **Step 1: Write failing persistence and isolation tests**

Add tests named `acceptance_is_persisted_after_store_reload`,
`acceptance_is_scoped_to_user_id`, `new_policy_version_requires_acceptance`,
`record_acceptance_stores_current_version`, and `current_terms_are_marked_as_draft`.
Assert that the stored current version survives a fresh `SimpleDatabase`
instance using the same test store, that a second account remains unaccepted,
and that changing the service's policy version invalidates the previous
acceptance.

- [ ] **Step 2: Run the focused tests and verify they fail**

Run: `flutter test test/terms_acceptance_test.dart`
Expected: FAIL because the policy and acceptance APIs do not exist yet.

- [ ] **Step 3: Implement the policy model, local store methods, service, and provider**

Use the existing `_preferences` JSON persistence so no database schema or
dependency change is needed. Persist the acceptance version and surface write
errors; do not report success when the local write fails.

- [ ] **Step 4: Add the draft review copy**

Create `docs/rhu-materials/draft-terms-and-privacy-notice.md` with the exact
version, draft/non-approval notice, policy sections rendered by the app, and
clear placeholders for the RHU's approved contact and approver. Do not claim
legal or regulatory compliance.

- [ ] **Step 5: Implement the shared policy presentation**

Create `TermsDocumentView` as a scrollable presentation of `TermsDocument`,
with the draft warning visible before the policy content. Keep acknowledgement
controls outside the widget so reading the document cannot record acceptance.

- [ ] **Step 6: Run the focused tests and verify they pass**

Run: `flutter test test/terms_acceptance_test.dart`
Expected: PASS for persistence and account/version isolation.

- [ ] **Step 7: Commit the completed task**

```bash
git add lib/src/services/terms_document.dart lib/src/services/terms_acceptance_service.dart lib/src/widgets/terms_document_view.dart lib/src/database/simple_database.dart lib/src/providers/providers.dart docs/rhu-materials/draft-terms-and-privacy-notice.md test/terms_acceptance_test.dart
git commit -m "feat: add versioned terms acceptance"
```

## Task 2: Require Acceptance Before Login Completion

**Files:**
- Modify: `lib/src/screens/login_screen.dart`
- Use: `lib/src/widgets/terms_document_view.dart`
- Test: `test/login_screen_mobile_test.dart`

**Interfaces:**
- Login completion uses `TermsAcceptanceService.hasAcceptedCurrent(user.id)` before publishing a signed-in user or navigating to `user.homePath`.
- If no local current-version acceptance exists, a visible required checkbox and link opening the full policy content must be available before password, PIN, biometric, or OTP login is submitted.
- After successful authentication, call `recordAcceptance(user.id)` before setting `currentUserProvider`; if recording fails, keep protected access blocked and display an actionable error.
- A user with a locally recorded current-version acceptance can continue without repeating acknowledgement; a new account or a prior-version acceptance requires acknowledgement.

- [ ] **Step 1: Write failing login-gate widget tests**

Add tests named `password_login_requires_terms_acceptance`,
`pin_login_requires_terms_acceptance`, `biometric_login_requires_terms_acceptance`,
`otp_login_records_acceptance_before_completing_sign_in`, and
`accepted_current_version_does_not_prompt_again`. Assert that submitting without
the required checkbox does not call authentication, and that successful
acceptance is recorded before the user is published or navigation occurs.

- [ ] **Step 2: Run the focused widget tests and verify they fail**

Run: `flutter test test/login_screen_mobile_test.dart`
Expected: FAIL because the login form has no Terms gate.

- [ ] **Step 3: Add the required acknowledgement to the login form**

Use `hasAcceptedCurrentForEmail` for password login and the remembered account
email for PIN/biometric/session unlock. Unknown accounts and accounts with an
outdated version must affirm the checkbox before login can be submitted. Link
to a dialog containing `TermsDocumentView` without treating opening the
document as acceptance.

- [ ] **Step 4: Gate every successful authentication callback**

Route password success, OTP completion, PIN unlock, biometric unlock, and
session unlock through a single acceptance check before `_completeLogin`
publishes `currentUserProvider` or navigates. Record a newly accepted version
for the authenticated user before completing navigation.

- [ ] **Step 5: Run the focused widget tests and verify they pass**

Run: `flutter test test/login_screen_mobile_test.dart`
Expected: PASS for acceptance gating and existing responsive login behavior.

- [ ] **Step 6: Commit the completed task**

```bash
git add lib/src/screens/login_screen.dart test/login_screen_mobile_test.dart
git commit -m "feat: gate login on terms acceptance"
```

## Task 3: Gate Restored Sessions and Provide a Full Terms Screen

**Files:**
- Modify: `lib/src/routing/app_router.dart`
- Create: `lib/src/screens/terms_acceptance_screen.dart`
- Use: `lib/src/widgets/terms_document_view.dart`
- Test: `test/terms_route_test.dart`

**Interfaces:**
- Route `/terms` renders the authenticated user's current policy and is the only permitted destination when the router detects an unaccepted current version.
- `appRouterProvider` checks acceptance for a restored `currentUserProvider` before redirecting to remembered/home locations; the `/terms` route remains reachable while acceptance is missing.
- Successful acknowledgement records the current version, then navigates to the user's authorized home path.
- Refusal logs out, clears `currentUserProvider`, and navigates to `/login`.
- Service failures remain visible on `/terms` with a retry action; router logic must fail closed rather than returning a protected home route.

- [ ] **Step 1: Write failing restored-session and refusal tests**

Add tests named `restored_session_redirects_to_terms`,
`accepting_terms_opens_authorized_home`,
`declining_terms_logs_out_and_returns_to_login`, and
`terms_persistence_error_keeps_protected_route_blocked`. Assert that a missing
or outdated acceptance never renders a protected destination.

- [ ] **Step 2: Run the focused route tests and verify they fail**

Run: `flutter test test/terms_route_test.dart`
Expected: FAIL because no Terms route or router acceptance check exists.

- [ ] **Step 3: Add `/terms` and enforce the router redirect**

Check acceptance before both remembered-route and home-path redirects. Preserve
the user's intended destination only if it is allowed by the existing
`_canAccessRoute` check after acceptance.

- [ ] **Step 4: Implement accept, retry, and refuse behavior**

Render the same policy sections and draft notice used by login. Disable the
accept action while persistence is in progress, show persistence errors
explicitly, and leave the user on `/terms` until acceptance is durable.

- [ ] **Step 5: Run the focused route tests and verify they pass**

Run: `flutter test test/terms_route_test.dart`
Expected: PASS for restored sessions, refusal, retry, and fail-closed routing.

- [ ] **Step 6: Commit the completed task**

```bash
git add lib/src/routing/app_router.dart lib/src/screens/terms_acceptance_screen.dart test/terms_route_test.dart
git commit -m "feat: gate restored sessions on terms"
```

## Task 4: Verify the Stage 1 Acceptance Flow

**Files:**
- Test: `test/terms_acceptance_test.dart`
- Test: `test/login_screen_mobile_test.dart`
- Test: `test/terms_route_test.dart`
- Verify: existing login, OTP, and route tests

- [ ] **Step 1: Run all focused Terms and login tests**

Run: `flutter test test/terms_acceptance_test.dart test/login_screen_mobile_test.dart test/terms_route_test.dart`
Expected: PASS.

- [ ] **Step 2: Run related existing authentication tests**

Run: `flutter test test/otp_login_test.dart test/pin_lockout_test.dart test/navigation_memory_test.dart`
Expected: PASS with no regression in OTP verification, PIN lockout, or remembered-route navigation.

- [ ] **Step 3: Run static analysis**

Run: `flutter analyze`
Expected: no new analyzer errors in changed files.

- [ ] **Step 4: Check the Stage 1 redemonstration outcomes**

Verify manually that a first-use account sees and must accept the Terms before
sign-in; a returning current-version account continues without repeat consent;
a changed policy version prompts again; password, OTP, PIN, biometric, and
restored-session paths stay blocked until acceptance; and the policy is clearly
identified as a draft for RHU review.

## Later Plans (Not Included Here)

Create separate plans for the remaining approved design stages: required field
and document validation plus Middle Name labels; account archive/recovery;
partner-approved RHU branding/forms/certificate integration; and PWA offline
verification. Do not mark those checklist items complete as part of this plan.
