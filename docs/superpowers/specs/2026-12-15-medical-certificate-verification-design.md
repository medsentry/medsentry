# Medical Certificate Verification Design

## Intent

Make newly issued MedSentry medical certificates match the supplied Madrid
District Hospital reference more closely, show the supplied hospital seal beside
MedSentry branding, and let a recipient scan a QR code to verify that the
certificate was issued through MedSentry and has not been revoked.

The QR is a lookup into a server-issued record. It is not a cryptographic
signature, proof of a clinician's professional standing, or a substitute for
the clinic's own legal approval and signing requirements.

## Current state

- MedSentry is a Flutter app hosted as a web PWA on Vercel, with Supabase Auth
  and PostgreSQL. Web deep links currently redirect to login except password
  recovery.
- The medical certificate PDF and live preview use the A4 layout implemented
  in the previous change. They currently show draft/invalid labels and
  nonfunctional seal/QR placeholders.
- Issued certificate details are stored in the local database. There is no
  server-side certificate table, so the existing local record cannot support
  independent public verification or revocation status.
- The user supplied `assets/images/madrid_district_hospital_seal.png`. The
  project has no MedSentry product logo; `web/icons/Icon-512.png` is the
  default Flutter icon, not a MedSentry mark.
- The app already uses a Supabase publishable key in the client. A service-role
  secret must never be embedded in the Flutter app or public build.

## Goals

- Use the supplied Madrid District Hospital seal and a MedSentry wordmark in
  the certificate header, and the seal in the lower-left seal position.
- Replace the inactive QR placeholder with a real QR code in a final issued
  PDF. Scanning it opens a public verification page on
  `https://www.medsentryrhu.com`.
- Store a server-authoritative, revocable verification record for newly issued
  medical certificates.
- Keep patient name, HRN, diagnosis/findings, requester, purpose, and other
  clinical or identifying details out of the public verification response.
- Remove the draft watermark only for a certificate whose server record has
  been successfully issued. The on-screen preview remains clearly marked as a
  draft and its QR position remains marked inactive.
- Preserve existing local issued-certificate records, patient-summary PDFs,
  clinic isolation, and archive behavior.

## Proposed behavior

### Certificate appearance

- A4 portrait. MedSentry wordmark at the upper-left, supplied hospital seal at
  the upper-right, and the existing Republic/province/clinic/address/contact
  heading centered between them.
- Keep the reference's certificate/HRN numbers at upper-right, date, centered
  title, underlined patient fields, findings, requester/purpose line, and
  lower-right issuer/license block.
- Use the supplied hospital seal at the lower-left in the reference's seal
  position and a black-and-white QR at the lower-right.
- The verification route and QR token are printed only in PDFs created after
  successful server issuance. The preview has no active token and retains the
  draft warning.
- Because there is no MedSentry logo image in the repository, render “MedSentry”
  as a wordmark using the existing app type and brand color. This is a
  temporary builder call; replace it with approved artwork if the user later
  supplies one. Do not use the default Flutter icon as MedSentry branding.

### Issuance and verification

1. A signed-in, active Admin or Staff account with a clinic assignment and a
   non-empty license number requests a certificate issuance. Super Admin
   accounts without a clinic cannot issue one.
2. A database function checks the authenticated profile and creates a pending
   verification record, assigning its unique certificate number and random
   opaque QR token on the server. It stores only verification metadata:
   certificate number/type, clinic, issuer name/license, timestamps, and
   pending/issued/revoked status. It stores no patient fields or clinical
   content.
3. The app builds the final PDF in memory with the server-issued number and a
   QR encoding `https://www.medsentryrhu.com/verify?token=<opaque-token>`.
4. Only after PDF generation succeeds does an authenticated server operation
   change the pending record to issued. The app must not make the PDF available
   to print or save until that transition succeeds. Network/backend failure
   blocks final unwatermarked output and explains the failure; preview remains
   available as draft. A user canceling the browser's print/save dialog after
   issuance does not undo issuance.
5. `/verify` is a public Flutter route that bypasses the login redirect only
   for that route. It calls a public Supabase Edge Function with the token and
   displays `Valid`, `Revoked`, `Pending`, or `Not found`, plus only the
   certificate number, certificate type, clinic name, issue date, issuer name,
   and license number. It does not show patient identity or health details.
6. Authorized clinic Admins and the original issuer can revoke an issued
   certificate. Revocation is recorded server-side and audited; subsequent
   scans show `Revoked`. Revocation does not delete the record.
7. Archived certificates without a server-issued verification token remain
   historical records. Reprints of them remain clearly marked draft and do
   not gain a newly generated authenticity QR. Reprinting a newly issued
   certificate reuses its original certificate number and QR token; it does
   not create another issuance. A changed certificate must be issued as a new
   record.
8. The printed and public issue date is the certificate's date-only value
   captured when issuance is requested. The server separately records the
   finalization timestamp for audit and lifecycle control.
9. The server record is authoritative. If server issuance succeeds but saving
   the local archive copy fails, report that the certificate is issued and
   that local archiving failed; allow the client to retry archiving the same
   issued record without issuing a second certificate.
10. Pending records expire after 24 hours and cannot be verified as valid.
    Expired pending records are marked expired during later issuance requests;
    no scheduled cleanup service is required for this feature.

## Security and privacy

- The QR contains only a random lookup token and public verification URL, never
  patient identifiers or certificate contents.
- Public clients cannot select the verification table. The Edge Function uses
  a server-held Supabase service-role secret to look up one exact token and
  returns an explicit allowlist of public fields. The secret is never shipped
  to Vercel's static Flutter bundle or the repository.
- Database issuance/finalization/revocation functions enforce active user,
  role, clinic, issuer, and status transitions; clients cannot assign issuer
  identity, status, clinic, or certificate number.
- Public verification means “this MedSentry record says this certificate
  number/type was issued by this clinic/issuer and is not revoked.” It does not
  validate a PRC license against an external registry, verify a handwritten
  signature, or cryptographically detect edits to every printed field.
- Final output is not digitally signed. No copy of a real clinician signature
  is synthesized or embedded.

## Scope and non-goals

- Include a Supabase migration, issuer/finalization/revocation database
  functions, a minimal public verification Edge Function, Flutter issue and
  verification UI, QR generation in the existing PDF stack, and focused tests.
- Keep the public lookup endpoint restricted to safe verification metadata.
- Do not build patient-facing record access, expose patient details through QR,
  claim that a license was externally validated, generate a clinician
  signature, or label an unverified PDF official.
- Do not deploy the migration or Edge Function to the live Supabase project,
  or deploy the application, until those release actions are explicitly
  approved and the required environment is confirmed.

## Builder calls

- Use a MedSentry text wordmark in the existing brand color until approved
  MedSentry artwork is supplied.
- Use the supplied hospital seal as provided; do not redraw it or reproduce
  other official marks from the reference photo.
- Allow active, clinic-linked Admin/Staff users with a configured license
  number to issue; require their authenticated MedSentry account as the
  issuance attribution. This is application authorization, not independent
  professional-credential validation.
- Treat the server's issued state transition—not browser print-dialog
  completion—as issuance. The generated PDF is withheld until finalization
  succeeds; canceling a later print/save dialog leaves the issued record
  available for reprint with the same QR token.
- Preserve the original token and number for reprints. Use the certificate's
  captured date-only value as the printed/public issue date, and keep the
  server finalization timestamp separately for audit.
- Keep server issuance authoritative if local archive persistence fails:
  show the distinct failure and retry local persistence idempotently.
- Expire pending records after 24 hours and mark stale records expired during
  subsequent issuance requests rather than adding a scheduled cleanup service.
- Do not persist patient or clinical details in the public verification
  registry; retain the existing local certificate record for the clinic's
  internal registry.
- Keep deployment separate from implementation; live Supabase/Vercel changes
  require explicit release approval.

## Acceptance criteria

- The certificate header has a MedSentry wordmark and the supplied hospital
  seal, and the lower-left seal position uses the supplied seal asset.
- A live preview is still unmistakably a draft and does not display a scannable
  authenticity claim.
- An authorized online issue creates a unique server record and a scannable QR
  whose URL opens the public verification route.
- The verification route is accessible without login, reads current status
  from the server, and shows only the allowlisted fields.
- Unknown, pending, valid, and revoked tokens produce distinct truthful states.
- Expired pending tokens are not reported as valid, and repeated issuance does
  not create duplicate records when retrying local archive persistence.
- Unauthenticated, inactive, unlicensed, unassigned, or unauthorized users
  cannot issue, finalize, or revoke records.
- Network, server, and PDF errors never produce success-shaped “valid” output.
- Existing local certificates and patient-summary PDF generation continue to
  work; historical certificates do not acquire active verification tokens.
- Tests cover QR URL encoding, public response data minimization, route access,
  authorization/status transitions, requester persistence, and PDF generation.
- The implementation passes focused tests, analyzer, and migration/RLS checks.

## Decisions already established

- The user supplied the Madrid District Hospital seal asset for certificate
  branding.
- The user selected the privacy-safe verification view, excluding patient
  identity and medical details.
- The user previously selected the verified-issuance scope and approved
  clearly marked placeholders until real assets/verification were available.

## Remaining constraint

- No standalone MedSentry logo artwork is present. This design uses a text
  wordmark as a temporary builder call; approved product artwork can replace it
  later without changing QR verification.
