# Medical Certificate Verification Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Issue branded medical certificates with a server-backed QR code that publicly verifies current issuance and revocation status without exposing patient or clinical information.

**Architecture:** Supabase PostgreSQL owns issuance identifiers, tokens, authorization, status transitions, and revocation. A public Edge Function performs an exact-token lookup and returns a fixed safe-field allowlist. Flutter requests issuance, generates a PDF with the server token, finalizes issuance before exposing the PDF, persists the local record, and serves an unauthenticated verification route.

**Tech Stack:** Flutter/Dart, Riverpod, GoRouter, `pdf`, `printing`, Supabase PostgreSQL migrations/RPC, Supabase Edge Functions (Deno).

**Spec:** `docs/superpowers/specs/2026-12-15-medical-certificate-verification-design.md`

## Global Constraints

- The QR encodes `https://www.medsentryrhu.com/verify?token=<opaque-token>`.
- The public verification response omits patient name, HRN, diagnosis/findings, requester, purpose, and all other patient or clinical details.
- Remove the draft watermark only for a certificate whose server record has been successfully issued; the preview remains clearly marked as a draft and its QR position remains marked inactive.
- Issuance is limited to active, clinic-linked Admin/Staff accounts with a non-empty license number; Super Admin accounts without a clinic cannot issue.
- Reprinting a newly issued certificate reuses its original certificate number and QR token; archived records without a server-issued token remain drafts and do not gain a verification QR.
- The printed/public issue date is the certificate's date-only value captured when issuance is requested; the server separately records finalization time.
- Pending records expire after 24 hours and cannot be verified as valid.
- Server issuance is authoritative. If local archive persistence fails, report the issued/local-archive failure distinctly and permit an idempotent retry.
- Patient-summary PDF generation and existing local certificate records must continue to work.
- Before implementing Supabase changes, fetch the current Supabase changelog and relevant database/RLS and Edge Function documentation; follow any relevant breaking-change links.
- Never expose the Supabase service-role key to Flutter, Vercel's static bundle, or the repository.
- Do not deploy the migration, Edge Function, or application to production without separate explicit release approval.

## Review Focus

1. **Token input is malformed, unknown, or expired:** reject malformed input, return `Not found` for unknown/expired tokens, and never return a valid result. Test in the Edge Function and public verification screen.
2. **The caller is unauthenticated, inactive, unlicensed, unassigned, or from another clinic:** deny request/finalize/revoke and keep table access closed. Test the database functions and RLS.
3. **A caller tries an invalid status transition or unauthorized revocation:** preserve issued/revoked state and audit successful revocation only. Test database status transitions.
4. **PDF generation, finalization, local persistence, or browser print/save fails:** never expose an unfinalized PDF, preserve an issued record after a later dialog cancellation, and allow retry without a duplicate issuance. Test the issuance workflow.
5. **A historical or archived record has no token, or an issued record is reprinted/revoked:** keep historical output in draft form; preserve the original token on reprint and let a scan show current server status. Test model persistence, PDF mode, and registry actions.

---

## File Structure

- Create a Supabase migration for `certificate_verifications`, private access, and authenticated create/finalize/revoke RPCs.
- Create `supabase/tests/certificate_verification_test.sql` for authorization, expiry, uniqueness, and lifecycle checks.
- Create `supabase/functions/verify-certificate/index.ts` and a pure response helper/test for public lookup and response minimization.
- Modify `supabase/config.toml` to make only the public verification Edge Function callable without a JWT.
- Create `lib/src/models/certificate_verification.dart` for pending issuance and public verification result/status types.
- Create `lib/src/services/certificate_verification_service.dart` for RPC and Edge Function calls; expose it through `lib/src/providers/feature_providers.dart`.
- Modify `lib/src/models/issued_certificate.dart` to persist verification record ID/token and issuer user ID for safe reprints and revocation controls.
- Modify `lib/src/services/certificate_service.dart` to render the seal, MedSentry wordmark, and QR only for verified PDFs while retaining draft markings otherwise.
- Modify `pubspec.yaml` to bundle the already-supplied seal asset at `assets/images/madrid_district_hospital_seal.png`.
- Modify `lib/src/screens/certificates_screen.dart` to issue, persist, reprint, and revoke verified certificates without changing patient-summary behavior.
- Create `lib/src/screens/certificate_verification_screen.dart` and register `/verify` in `lib/src/routing/app_router.dart`.
- Add focused tests in `test/certificate_verification_service_test.dart`, `test/certificate_verification_screen_test.dart`, `test/certificates_screen_test.dart`, `test/terms_route_test.dart`, and `test/brand_logo_pdf_test.dart`.

## Task 1: Create the Server Verification Registry

**Files:**
- Create: migration using `supabase migration new certificate_verification_registry`
- Create: `supabase/tests/certificate_verification_test.sql`

**Interfaces:**
- Produces `public.medsentry_create_certificate_verification(p_certificate_type text, p_issue_date date)`, returning `verification_id uuid`, `certificate_number text`, `verification_token uuid`, and `issuer_user_id uuid`.
- Produces `public.medsentry_finalize_certificate_verification(p_verification_id uuid) returns void`.
- Produces `public.medsentry_revoke_certificate_verification(p_verification_id uuid) returns void`.
- Creates `public.certificate_verifications` with only certificate number/type, clinic, issuer identity/name/license, issue date, opaque token, status, and lifecycle timestamps. It contains no patient or clinical fields.

- [ ] **Step 1: Check current Supabase guidance**

Fetch `https://supabase.com/changelog.md`, follow relevant breaking-change entries, and consult current Supabase documentation for PostgreSQL functions, RLS/grants, and Edge Functions before editing the migration.

- [ ] **Step 2: Write database lifecycle/security tests**

Create pgTAP cases for: active licensed clinic Admin/Staff can request; inactive, unlicensed, unassigned, Super Admin, and unauthenticated callers cannot; tokens and certificate numbers are unique; only the original issuer can finalize an unexpired pending record; expired pending records cannot finalize; clinic Admin or original issuer can revoke; cross-clinic and unrelated users cannot revoke; revoked records cannot return to issued; and anon/authenticated roles cannot select the registry table directly.

- [ ] **Step 3: Run the database tests and confirm they fail**

Run: `supabase test db`
Expected: the new tests fail because the registry and RPCs do not exist yet.

- [ ] **Step 4: Implement the migration**

Add a unique random token and server-generated unique certificate number, `pending`/`issued`/`revoked`/`expired` lifecycle state, a 24-hour pending expiry, and server timestamps. Enable RLS and revoke direct table access from `PUBLIC`, `anon`, and `authenticated`. Implement the three RPCs as narrowly scoped `SECURITY DEFINER` functions with an empty `search_path`, explicit `auth.uid()`/active profile/role/clinic/license checks, revoked default execute grants, and execute grants only to `authenticated`. Finalization must require the original issuer and an unexpired pending record. Revocation must allow only the same-clinic Admin or original issuer, record the actor/time, and write an audit log. Each later create request marks stale pending rows expired.

- [ ] **Step 5: Run database tests and advisors**

Run: `supabase test db`
Expected: all certificate verification pgTAP assertions pass.

Run: `supabase db advisors`
Expected: no new security findings for the registry, grants, or functions.

## Task 2: Add the Public Verification Endpoint

**Files:**
- Create: `supabase/functions/verify-certificate/index.ts`
- Create: `supabase/functions/verify-certificate/response.ts`
- Create: `supabase/functions/verify-certificate/response_test.ts`
- Modify: `supabase/config.toml`

**Interfaces:**
- Accepts `POST` JSON `{ "token": "<uuid>" }`; returns `{ "status": "not_found" }`, `{ "status": "pending" }`, `{ "status": "valid", ...safeFields }`, or `{ "status": "revoked", ...safeFields }`.
- `safeFields` is exactly `certificate_number`, `certificate_type`, `clinic_name`, `issue_date`, `issuer_name`, and `issuer_license`.
- The Edge Function uses the server-held service-role secret only for one exact token lookup; Flutter receives no privileged key.

- [ ] **Step 1: Write helper tests**

Test valid UUID acceptance, malformed token rejection, pending/unknown/expired status mapping, and that valid/revoked response serialization contains only the six named public fields and no patient or clinical data.

- [ ] **Step 2: Run the helper tests and confirm they fail**

Run: `deno test supabase/functions/verify-certificate/response_test.ts`
Expected: FAIL because the response helper does not exist.

- [ ] **Step 3: Implement the response helper and Edge Function**

Validate the HTTP method and token before querying. Return unknown/expired records as `not_found`; return pending records as `pending`; expose only the fixed allowlist for issued/revoked records. Do not log tokens or registry payloads. Return explicit non-success HTTP errors for malformed requests and backend failures.

- [ ] **Step 4: Configure and test the public endpoint**

Set `verify_jwt = false` only for `verify-certificate` in `supabase/config.toml`; leave existing function settings unchanged. Run:

`deno test supabase/functions/verify-certificate/response_test.ts`

Expected: all response helper tests pass.

## Task 3: Add Flutter Verification Types and Service

**Files:**
- Create: `lib/src/models/certificate_verification.dart`
- Create: `lib/src/services/certificate_verification_service.dart`
- Modify: `lib/src/providers/feature_providers.dart`
- Create: `test/certificate_verification_service_test.dart`

**Interfaces:**
- `PendingCertificateIssuance` stores the `verificationId`, `certificateNumber`, `verificationToken`, and `issuerUserId` returned by the create RPC.
- `CertificateVerificationStatus` has `notFound`, `pending`, `valid`, and `revoked`.
- `CertificateVerificationResult` contains the status and only the six public fields when available.
- `CertificateVerificationService.requestIssuance({required String certificateType, required DateTime issueDate}) -> Future<PendingCertificateIssuance>`.
- `CertificateVerificationService.finalizeIssuance(String verificationId) -> Future<void>`.
- `CertificateVerificationService.revoke(String verificationId) -> Future<void>`.
- `CertificateVerificationService.verify(String token) -> Future<CertificateVerificationResult>`.
- Top-level `verificationUrlForToken(String token) -> String`.
- `certificateVerificationServiceProvider` exposes the service with an injectable `SupabaseClient` for tests.

- [ ] **Step 1: Write model and URL tests**

Test response parsing for each status, safe-field parsing, and that `verificationUrlForToken('opaque-token')` produces exactly `https://www.medsentryrhu.com/verify?token=opaque-token`.

- [ ] **Step 2: Run the service tests and confirm they fail**

Run: `flutter test test/certificate_verification_service_test.dart`
Expected: FAIL because the result types and service do not exist.

- [ ] **Step 3: Implement typed request/response handling**

Implement the RPC calls using the exact function names from Task 1 and invoke `verify-certificate` for public lookups. Keep the Supabase service key out of Dart code. Propagate backend errors rather than manufacturing a success or `valid` result.

- [ ] **Step 4: Run focused Flutter tests**

Run: `flutter test test/certificate_verification_service_test.dart`
Expected: all status parsing, safe-field, and URL tests pass.

## Task 4: Render Branded Draft and Verified PDFs

**Files:**
- Modify: `pubspec.yaml`
- Modify: `lib/src/services/certificate_service.dart`
- Modify: `test/brand_logo_pdf_test.dart`
- Modify: `lib/src/models/issued_certificate.dart`

**Interfaces:**
- Extend `CertificateService.generateCertificate` with optional `verificationUrl`; `null` keeps the draft/inactive-QR appearance, and a non-null URL renders an active QR and removes draft-only warnings.
- Add nullable `verificationId`, `verificationToken`, and `issuedByUserId` to `IssuedCertificate`, including `copyWith`, `toJson`, and `fromJson`.

- [ ] **Step 1: Add focused PDF/model tests**

Cover legacy JSON without verification fields, round-trip persistence of verification fields, draft PDF generation without a verification URL, and verified PDF generation with one. Both PDFs must remain valid PDF documents.

- [ ] **Step 2: Run the targeted tests and confirm the new cases fail**

Run: `flutter test test/brand_logo_pdf_test.dart`
Expected: new verification-field and verified-PDF cases fail before implementation.

- [ ] **Step 3: Bundle the supplied seal and implement conditional PDF rendering**

Add the existing seal asset to Flutter's asset list without changing its bytes. Add the MedSentry text wordmark and seal to the certificate header and lower-left seal position. Render the QR using the existing `pdf` package's QR barcode widget. Only omit draft warnings and the inactive QR placeholder when `verificationUrl` is present; patient-summary PDF rendering remains unchanged.

- [ ] **Step 4: Run the PDF/model tests**

Run: `flutter test test/brand_logo_pdf_test.dart`
Expected: all existing and new PDF/model tests pass.

## Task 5: Integrate Issuance, Local Archiving, Reprints, and Revocation

**Files:**
- Modify: `lib/src/screens/certificates_screen.dart`
- Modify: `lib/src/providers/feature_providers.dart`
- Modify: `lib/src/models/issued_certificate.dart`
- Create: `test/certificates_screen_test.dart`

**Interfaces:**
- Medical-certificate issuance calls `requestIssuance`, generates the PDF with the returned number/token and captured date, calls `finalizeIssuance`, saves the local record with verification metadata, and only then exposes the PDF to print/export.
- Patient-summary generation retains its existing local-only workflow.
- Local archive retry reuses the already-issued `IssuedCertificate` ID/verification ID and never requests a second server issuance.

- [ ] **Step 1: Add issuance-flow tests**

Test ordering and failure behavior: PDF-generation or finalization failure never reaches print/export; local archive failure reports “issued but not archived” and retry inserts the same record; browser print/save cancellation leaves the issued local record and token intact; patient-summary generation does not call the verification service.

- [ ] **Step 2: Run the new issuance tests and confirm they fail**

Run: `flutter test test/certificates_screen_test.dart`
Expected: the new workflow assertions fail against the current local-only flow.

- [ ] **Step 3: Replace client-generated IDs with the server issuance flow**

For medical certificates, request server issuance before generation, use the returned certificate number/token and captured date in the PDF, finalize only after PDF bytes are generated, persist the local record before invoking browser print/save, and block output if finalization fails. If local persistence fails after finalization, show the distinct issued-but-not-archived error and an idempotent retry using the same record. Do not treat cancellation of the later print/save dialog as issuance failure.

- [ ] **Step 4: Preserve QR on reprints and add revocation**

For records with a stored verification token, reprints use the same token/URL and certificate number; records without one remain clearly draft. Add a revoke action for clinic Admins and the original issuer, call the server revoke RPC, refresh the registry, and display server errors without optimistic success. The public scan must continue to read current server status.

- [ ] **Step 5: Run issuance and regression tests**

Run:

`flutter test test/certificates_screen_test.dart`
`flutter test test/brand_logo_pdf_test.dart`

Expected: issuance/retry/reprint/revocation assertions and existing requester/PDF tests pass.

## Task 6: Add the Public Verification Route and Screen

**Files:**
- Create: `lib/src/screens/certificate_verification_screen.dart`
- Modify: `lib/src/routing/app_router.dart`
- Modify: `test/terms_route_test.dart`
- Create: `test/certificate_verification_screen_test.dart`

**Interfaces:**
- `/verify?token=<opaque-token>` is a public Flutter route; it bypasses login, terms acceptance, and remembered-location redirects only for this exact path.
- The screen calls `CertificateVerificationService.verify` and renders truthful `Valid`, `Revoked`, `Pending`, or `Not found` states with only the allowed metadata.

- [ ] **Step 1: Write route and screen tests**

Test cold-start URL preservation for `/verify?token=...`, unauthenticated access without redirect to login/terms, and rendering for valid/revoked/pending/not-found results. Assert no patient or clinical field is displayed.

- [ ] **Step 2: Run route/screen tests and confirm they fail**

Run: `flutter test test/terms_route_test.dart test/certificate_verification_screen_test.dart`
Expected: the new public-route and screen tests fail before implementation.

- [ ] **Step 3: Implement the public route and status screen**

Preserve the verification path and query on web startup. Return early from auth redirection only when `state.uri.path == '/verify'`; register the screen outside the signed-in shell. Validate the token query parameter, show a loading state, and render explicit backend/error states without claiming validity.

- [ ] **Step 4: Run route and screen tests**

Run: `flutter test test/terms_route_test.dart test/certificate_verification_screen_test.dart`
Expected: public route access and each status/privacy assertion pass; existing password recovery and terms-route tests remain green.

## Final Verification

- [ ] Run `supabase test db`; expected: all database lifecycle and authorization tests pass.
- [ ] Run `supabase db advisors`; expected: no new security findings.
- [ ] Run `deno test supabase/functions/verify-certificate/response_test.ts`; expected: all Edge Function response tests pass.
- [ ] Run `flutter test test/certificate_verification_service_test.dart test/certificate_verification_screen_test.dart test/certificates_screen_test.dart test/terms_route_test.dart test/brand_logo_pdf_test.dart`; expected: all focused Flutter tests pass.
- [ ] Run `flutter analyze`; expected: no new analyzer issues.
- [ ] Run `flutter build web`; expected: the public verification route and seal asset compile into the static web build.
- [ ] Confirm the implementation does not deploy to Supabase or Vercel; production release requires separate explicit approval.
