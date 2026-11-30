# MedSentry Re-demonstration Checklist Design

## Intent

Prepare MedSentry for the panel's re-demonstration by implementing the supplied
system requirements and providing the requested supporting materials. The
working repository is a Flutter app with local-first data, Supabase sync, and a
Flutter web PWA.

## Goals

- Require acknowledgement of the Terms and Conditions before login or access.
- Make required fields and required supporting documents obvious, validate them
  before a form advances or submits, and give useful reminders.
- Replace every user-facing “Middle Initial” label with “Middle Name” without
  changing the stored field until compatibility is verified.
- Complete account archive, recovery, and permanent deletion, including the
  exact “Recover Account” and “Delete Permanently” actions.
- Use partner-approved RHU branding and certificate/form layouts.
- Verify installed and offline PWA behavior and close any demonstrated gaps.
- Provide focused tests and a re-demonstration checklist for the changed flows.

## Current state observed

- `web/manifest.json` and `web/sw.js` already provide PWA metadata and offline
  app-shell caching. This work should verify real offline behavior and repair
  gaps, not replace the PWA.
- Shared form components already append an asterisk and validate required text
  fields; individual screens still need a completeness pass.
- Patient create/edit/detail screens and the exported patient report still
  display “Middle Initial.”
- The document upload dialog requires a patient, title, type, and file, but the
  repository does not establish an RHU-approved checklist of supporting
  document types.
- The certificate service creates a generic PDF template. It is not verified
  as the partner RHU's official format.
- The archive screen currently covers patient records. Uncommitted work in the
  worktree adds account/RHU archive foundations and role-scoped account
  archive/recovery/permanent-delete actions in staff management. Account
  permanent-delete confirmation says clinical records and audit history remain.
  That work is user-owned and must be preserved, reviewed in place, and
  integrated rather than reverted or overwritten.
- The repository contains a Madrid seal and generic app icons, but no asset or
  document was identified as the partner RHU's approved identity or certificate
  source.

## Proposed implementation

### Authentication and consent

Add a Terms and Conditions/Privacy Notice view linked from login and require
affirmative acceptance before password, PIN, biometric, or other login paths
can establish an authenticated session. Record acceptance against a policy
version and the authenticated account so a later revision can require renewed
acceptance. The app must not imply that draft legal wording is institutionally
approved.

### Forms and supporting documents

Use the existing shared form components and validation patterns. Audit
registration, patient edit, staff, RHU, certificate, and document flows for
required labels, inline errors, and blocked continuation/submission. Add a
visible reminder when required values are missing. Mark supporting documents
required only from the partner-approved form/document list; do not silently
invent clinical or administrative requirements. Keep client validation and
server/database constraints consistent where the data model supports them.

### Patient name field

Change display labels and help text from “Middle Initial” to “Middle Name” in
patient creation, editing, detail views, and patient report exports. Keep the
existing persisted `middleName` field and its current validation/requiredness
unless a discovered schema or approved intake form requires a migration.

### Archive and recovery

Extend the archive experience to include deleted accounts while preserving
patient-record archiving. Scope account visibility and actions to the existing
authorization model. Recovery must reactivate the account and make the result
visible in staff management; permanent deletion must be destructive,
permission-checked, confirmed, audited, and report failures explicitly. Review
the in-progress account/RHU changes before adding duplicate services, UI, or
migrations.

### RHU identity, forms, and certificates

Create draft Terms and Conditions/Privacy Notice wording and draft RHU form and
certificate layouts only as review materials. Mark them clearly as drafts and
do not describe them as official or issue them as authentic certificates.
Integrate final artwork and field/layout requirements only from partner-approved
source files. Keep branding replaceable through existing settings/assets rather
than embedding an unapproved logo or seal.

### PWA verification

Exercise installation, responsive layouts, startup, and offline app-shell
loading on the Flutter web build. Verify that cached startup resources are
available offline and that data-dependent actions fail safely or explain that
connectivity is needed. Fix only gaps demonstrated by those checks.

## Constraints and non-goals

- Do not fabricate an RHU identity, claim a generated certificate is official,
  or silently invent required documents or legal obligations.
- Draft wording and layouts are not legal advice or institutional approval.
- Preserve existing user changes and avoid unrelated refactors.
- Do not broaden patient archive behavior while implementing account recovery.
- Do not change data schemas unless the selected acceptance-recording or account
  lifecycle behavior requires it and compatibility is verified.

## Proposed staged sequence

### Stage 1: Terms and Conditions

- Review password, PIN, biometric, session restore, and routing/login paths.
- Create clearly marked draft Terms and Conditions/Privacy Notice wording for
  RHU review; do not present it as approved legal policy.
- Implement versioned, per-account acceptance and prevent authentication or
  system access until the current version is accepted.
- Add focused tests for every authentication path and the acceptance-version
  renewal behavior.

### Later stages

1. Audit and improve required-field validation, required supporting-document
   rules (after RHU supplies the approved list), and replace all “Middle
   Initial” labels, including report exports.
2. Review and complete account archive/recovery/permanent-delete behavior,
   integrating existing uncommitted work without replacing it.
3. Prepare RHU form and certificate drafts as review-only materials; integrate
   the approved identity and official templates when supplied.
4. Verify PWA install, responsive layouts, and offline behavior, fixing only
   demonstrated gaps.
5. Run focused tests/analyze and the complete re-demonstration checklist across
   all implemented stages.

## Acceptance criteria

- A user cannot authenticate through password, PIN, biometric, or session
  unlock without the current required terms acknowledgement.
- Required fields visibly include `*`; missing values/documents produce clear
  field-level reminders and block progression/submission.
- No patient UI says “Middle Initial”; the persisted middle-name value remains
  complete.
- Authorized staff can find archived accounts, recover them, and permanently
  delete them with confirmation and observable success/failure; unauthorized
  users cannot perform those actions.
  - Permanent account deletion removes the account/auth identity while retaining
    associated clinical records and audit history, matching the existing
    confirmation copy.
- No draft certificate is presented as an official RHU certificate. Final
  certificate, forms, and branding match partner-approved source materials.
- The built PWA installs and launches cached app-shell content offline, and
  connectivity-dependent operations communicate their offline state.
- Focused tests cover introduced behavior and the supplied re-demonstration
  checklist is updated with actual results.

## Decisions still needed

- The partner RHU's approved logo/branding guide, certificate template, and
  official forms are not currently identified in the repository. Until supplied
  and approved, only clearly marked drafts can be produced.
- The official Terms and Conditions/Privacy Notice source text and approver
  need confirmation. Drafting can proceed for review, but deployment as binding
  policy requires partner approval.
- The exact list of mandatory supporting documents and the workflows requiring
  them must come from the partner RHU; the implementation should not guess.
- The proposed consent record is account-based and versioned, requiring
  re-acceptance when the policy version changes; confirm or change this behavior
  before implementation.
- Account deletion scope is a design call based on the existing UI: remove the
  user/auth identity but retain clinical records and audit history.
- The first implementation stage is the Terms and Conditions gate and its
  review-only Terms/Privacy draft; all other supplied checklist items remain
  later stages rather than being dropped.
