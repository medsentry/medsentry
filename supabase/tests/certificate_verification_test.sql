BEGIN;
SELECT no_plan();

SELECT ok(
  to_regclass('public.certificate_verifications') IS NOT NULL,
  'certificate verification registry exists'
);
SELECT ok(
  to_regprocedure('public.medsentry_create_certificate_verification(text,date)') IS NOT NULL,
  'authenticated issuance function exists'
);
SELECT ok(
  to_regprocedure('public.medsentry_finalize_certificate_verification(uuid)') IS NOT NULL,
  'authenticated finalization function exists'
);
SELECT ok(
  to_regprocedure('public.medsentry_revoke_certificate_verification(uuid)') IS NOT NULL,
  'authenticated revocation function exists'
);

SELECT CASE WHEN to_regclass('public.certificate_verifications') IS NULL THEN
  ok(false, 'registry has RLS enabled')
ELSE
  ok(
    (SELECT relrowsecurity FROM pg_class WHERE oid = to_regclass('public.certificate_verifications')),
    'registry has RLS enabled'
  )
END;

SELECT CASE WHEN to_regclass('public.certificate_verifications') IS NULL THEN
  ok(false, 'registry contains no patient or clinical columns')
ELSE
  ok(
    NOT EXISTS (
      SELECT 1
      FROM information_schema.columns
      WHERE table_schema = 'public'
        AND table_name = 'certificate_verifications'
        AND column_name = ANY (ARRAY[
          'patient_id', 'patient_name', 'hrn', 'diagnosis', 'findings',
          'requester_name', 'purpose', 'clinical_notes'
        ])
    ),
    'registry contains no patient or clinical columns'
  )
END;

SELECT CASE WHEN to_regclass('public.certificate_verifications') IS NULL THEN
  ok(false, 'client roles cannot select the registry table directly')
ELSE
  ok(
    NOT has_table_privilege('anon', 'public.certificate_verifications', 'SELECT')
      AND NOT has_table_privilege('authenticated', 'public.certificate_verifications', 'SELECT'),
    'client roles cannot select the registry table directly'
  )
END;

SELECT CASE WHEN to_regprocedure('public.medsentry_create_certificate_verification(text,date)') IS NULL THEN
  ok(false, 'anonymous callers cannot execute issuance')
ELSE
  ok(
    COALESCE(NOT has_function_privilege(
      'anon',
      to_regprocedure('public.medsentry_create_certificate_verification(text,date)'),
      'EXECUTE'
    ), false),
    'anonymous callers cannot execute issuance'
  )
END;

SELECT CASE WHEN to_regprocedure('public.medsentry_finalize_certificate_verification(uuid)') IS NULL THEN
  ok(false, 'anonymous callers cannot execute finalization')
ELSE
  ok(
    NOT has_function_privilege(
      'anon',
      to_regprocedure('public.medsentry_finalize_certificate_verification(uuid)'),
      'EXECUTE'
    ),
    'anonymous callers cannot execute finalization'
  )
END;

SELECT CASE WHEN to_regprocedure('public.medsentry_revoke_certificate_verification(uuid)') IS NULL THEN
  ok(false, 'anonymous callers cannot execute revocation')
ELSE
  ok(
    NOT has_function_privilege(
      'anon',
      to_regprocedure('public.medsentry_revoke_certificate_verification(uuid)'),
      'EXECUTE'
    ),
    'anonymous callers cannot execute revocation'
  )
END;

INSERT INTO public.clinics (id, name, code) VALUES
  ('13131313-1313-4131-8131-131313131313', 'Verification Clinic One', 'VERIFY-ONE'),
  ('24242424-2424-4242-8242-242424242424', 'Verification Clinic Two', 'VERIFY-TWO');

INSERT INTO auth.users (id, aud, role, email, raw_app_meta_data, raw_user_meta_data) VALUES
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'authenticated', 'authenticated', 'verify-admin-one@example.test',
   '{"role":"admin","clinic_id":"13131313-1313-4131-8131-131313131313"}',
   '{"first_name":"Ada","last_name":"Admin"}'),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'authenticated', 'authenticated', 'verify-staff-one@example.test',
   '{"role":"staff","clinic_id":"13131313-1313-4131-8131-131313131313"}',
   '{"first_name":"Sam","last_name":"Staff"}'),
  ('cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'authenticated', 'authenticated', 'verify-inactive@example.test',
   '{"role":"admin","clinic_id":"13131313-1313-4131-8131-131313131313"}',
   '{"first_name":"Ira","last_name":"Inactive"}'),
  ('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'authenticated', 'authenticated', 'verify-unlicensed@example.test',
   '{"role":"staff","clinic_id":"13131313-1313-4131-8131-131313131313"}',
   '{"license_number":"UNTRUSTED-METADATA","first_name":"Lee","last_name":"Unlicensed"}'),
  ('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee', 'authenticated', 'authenticated', 'verify-admin-two@example.test',
   '{"role":"admin","clinic_id":"24242424-2424-4242-8242-242424242424"}',
   '{"first_name":"Bea","last_name":"Admin"}'),
  ('ffffffff-ffff-4fff-8fff-ffffffffffff', 'authenticated', 'authenticated', 'verify-super@example.test',
   '{"role":"super_admin"}',
   '{"first_name":"Sid","last_name":"Super"}');

UPDATE public.users SET license_number = 'LIC-ADMIN-ONE'
WHERE auth_user_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
UPDATE public.users SET license_number = 'LIC-STAFF-ONE'
WHERE auth_user_id = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
UPDATE public.users SET license_number = 'LIC-INACTIVE', is_active = false
WHERE auth_user_id = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';
UPDATE public.users SET license_number = NULL
WHERE auth_user_id = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';
UPDATE public.users SET license_number = 'LIC-ADMIN-TWO'
WHERE auth_user_id = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee';

CREATE TEMP TABLE certificate_issue_results (
  scenario text NOT NULL,
  verification_id uuid NOT NULL,
  certificate_number text NOT NULL,
  verification_token uuid NOT NULL,
  issuer_user_id uuid NOT NULL
);
GRANT SELECT, INSERT ON certificate_issue_results TO authenticated;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', true);
SELECT set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","role":"authenticated"}', true);

SELECT CASE WHEN to_regprocedure('public.medsentry_create_certificate_verification(text,date)') IS NULL THEN
  ok(false, 'licensed clinic Admin can request an issuance')
ELSE
  lives_ok(
    $$INSERT INTO pg_temp.certificate_issue_results
      SELECT 'admin-issued', verification_id, certificate_number, verification_token, issuer_user_id
      FROM public.medsentry_create_certificate_verification('Medical Certificate', DATE '2026-12-15')$$,
    'licensed clinic Admin can request an issuance'
  )
END;

SELECT set_config('request.jwt.claim.sub', 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', true);
SELECT set_config('request.jwt.claims', '{"sub":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb","role":"authenticated"}', true);
SELECT CASE WHEN to_regprocedure('public.medsentry_create_certificate_verification(text,date)') IS NULL THEN
  ok(false, 'licensed clinic Staff can request an issuance')
ELSE
  lives_ok(
    $$INSERT INTO pg_temp.certificate_issue_results
      SELECT 'staff-expired', verification_id, certificate_number, verification_token, issuer_user_id
      FROM public.medsentry_create_certificate_verification('Medical Certificate', DATE '2026-12-15')$$,
    'licensed clinic Staff can request an issuance'
  )
END;
SELECT CASE WHEN to_regprocedure('public.medsentry_create_certificate_verification(text,date)') IS NULL THEN
  ok(false, 'Staff can request another independent issuance')
ELSE
  lives_ok(
    $$INSERT INTO pg_temp.certificate_issue_results
      SELECT 'staff-issued', verification_id, certificate_number, verification_token, issuer_user_id
      FROM public.medsentry_create_certificate_verification('Medical Certificate', DATE '2026-12-15')$$,
    'Staff can request another independent issuance'
  )
END;

SELECT set_config('request.jwt.claim.sub', 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee', true);
SELECT set_config('request.jwt.claims', '{"sub":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee","role":"authenticated"}', true);
SELECT CASE WHEN to_regprocedure('public.medsentry_create_certificate_verification(text,date)') IS NULL THEN
  ok(false, 'licensed Admin in another clinic can request an issuance')
ELSE
  lives_ok(
    $$INSERT INTO pg_temp.certificate_issue_results
      SELECT 'clinic-two-issued', verification_id, certificate_number, verification_token, issuer_user_id
      FROM public.medsentry_create_certificate_verification('Medical Certificate', DATE '2026-12-15')$$,
    'licensed Admin in another clinic can request an issuance'
  )
END;
RESET ROLE;

SELECT is(
  (SELECT count(*)::integer FROM pg_temp.certificate_issue_results),
  4,
  'authorized requests create four verification records'
);
SELECT is(
  (SELECT count(DISTINCT verification_token)::integer FROM pg_temp.certificate_issue_results),
  4,
  'each issued record has a unique token'
);
SELECT is(
  (SELECT count(DISTINCT certificate_number)::integer FROM pg_temp.certificate_issue_results),
  4,
  'each issued record has a unique certificate number'
);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', true);
SELECT set_config('request.jwt.claims', '{"sub":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb","role":"authenticated"}', true);
SELECT CASE WHEN to_regprocedure('public.medsentry_finalize_certificate_verification(uuid)') IS NULL THEN
  ok(false, 'a non-issuer cannot finalize another user pending record')
ELSE
  throws_ok(
    $$SELECT public.medsentry_finalize_certificate_verification(
      (SELECT verification_id FROM pg_temp.certificate_issue_results WHERE scenario = 'admin-issued')
    )$$,
    '42501',
    NULL,
    'a non-issuer cannot finalize another user pending record'
  )
END;
RESET ROLE;

SELECT CASE WHEN to_regclass('public.certificate_verifications') IS NULL THEN
  ok(false, 'an expired pending record cannot be finalized')
ELSE
  lives_ok(
    $$UPDATE public.certificate_verifications
      SET pending_expires_at = now() - interval '1 minute'
      WHERE id = (SELECT verification_id FROM pg_temp.certificate_issue_results WHERE scenario = 'staff-expired')$$,
    'test fixture marks one pending record as expired'
  )
END;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', true);
SELECT set_config('request.jwt.claims', '{"sub":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb","role":"authenticated"}', true);
SELECT CASE WHEN to_regprocedure('public.medsentry_finalize_certificate_verification(uuid)') IS NULL THEN
  ok(false, 'an expired pending record cannot be finalized')
ELSE
  throws_ok(
    $$SELECT public.medsentry_finalize_certificate_verification(
      (SELECT verification_id FROM pg_temp.certificate_issue_results WHERE scenario = 'staff-expired')
    )$$,
    '55000',
    NULL,
    'an expired pending record cannot be finalized'
  )
END;

SELECT CASE WHEN to_regprocedure('public.medsentry_finalize_certificate_verification(uuid)') IS NULL THEN
  ok(false, 'the original issuer can finalize an unexpired pending record')
ELSE
  lives_ok(
    $$SELECT public.medsentry_finalize_certificate_verification(
      (SELECT verification_id FROM pg_temp.certificate_issue_results WHERE scenario = 'staff-issued')
    )$$,
    'the original issuer can finalize an unexpired pending record'
  )
END;
RESET ROLE;

SELECT CASE WHEN to_regclass('public.certificate_verifications') IS NULL THEN
  ok(false, 'finalization changes pending status to issued')
ELSE
  results_eq(
    $$SELECT status::text FROM public.certificate_verifications
      WHERE id = (SELECT verification_id FROM pg_temp.certificate_issue_results WHERE scenario = 'staff-issued')$$,
    ARRAY['issued']::text[],
    'finalization changes pending status to issued'
  )
END;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', true);
SELECT set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","role":"authenticated"}', true);
SELECT CASE WHEN to_regprocedure('public.medsentry_finalize_certificate_verification(uuid)') IS NULL THEN
  ok(false, 'the Admin can finalize its own unexpired pending record')
ELSE
  lives_ok(
    $$SELECT public.medsentry_finalize_certificate_verification(
      (SELECT verification_id FROM pg_temp.certificate_issue_results WHERE scenario = 'admin-issued')
    )$$,
    'the Admin can finalize its own unexpired pending record'
  )
END;

SELECT CASE WHEN to_regprocedure('public.medsentry_revoke_certificate_verification(uuid)') IS NULL THEN
  ok(false, 'the original issuer can revoke an issued record')
ELSE
  lives_ok(
    $$SELECT public.medsentry_revoke_certificate_verification(
      (SELECT verification_id FROM pg_temp.certificate_issue_results WHERE scenario = 'admin-issued')
    )$$,
    'the original issuer can revoke an issued record'
  )
END;
RESET ROLE;

SELECT CASE WHEN to_regclass('public.certificate_verifications') IS NULL THEN
  ok(false, 'revocation changes issued status to revoked')
ELSE
  results_eq(
    $$SELECT status::text FROM public.certificate_verifications
      WHERE id = (SELECT verification_id FROM pg_temp.certificate_issue_results WHERE scenario = 'admin-issued')$$,
    ARRAY['revoked']::text[],
    'revocation changes issued status to revoked'
  )
END;

SELECT CASE WHEN to_regclass('public.audit_logs') IS NULL OR to_regclass('public.certificate_verifications') IS NULL THEN
  ok(false, 'successful revocation writes an audit event')
ELSE
  ok(
    EXISTS (
      SELECT 1 FROM public.audit_logs
      WHERE action = 'REVOKE_CERTIFICATE'
        AND entity_type = 'certificate_verification'
        AND entity_id = (SELECT verification_id::text FROM pg_temp.certificate_issue_results WHERE scenario = 'admin-issued')
    ),
    'successful revocation writes an audit event'
  )
END;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', true);
SELECT set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","role":"authenticated"}', true);
SELECT CASE WHEN to_regprocedure('public.medsentry_finalize_certificate_verification(uuid)') IS NULL THEN
  ok(false, 'a revoked record cannot be finalized again')
ELSE
  throws_ok(
    $$SELECT public.medsentry_finalize_certificate_verification(
      (SELECT verification_id FROM pg_temp.certificate_issue_results WHERE scenario = 'admin-issued')
    )$$,
    '55000',
    NULL,
    'a revoked record cannot be finalized again'
  )
END;
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee', true);
SELECT set_config('request.jwt.claims', '{"sub":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee","role":"authenticated"}', true);
SELECT CASE WHEN to_regprocedure('public.medsentry_finalize_certificate_verification(uuid)') IS NULL THEN
  ok(false, 'the second clinic Admin can finalize its own pending record')
ELSE
  lives_ok(
    $$SELECT public.medsentry_finalize_certificate_verification(
      (SELECT verification_id FROM pg_temp.certificate_issue_results WHERE scenario = 'clinic-two-issued')
    )$$,
    'the second clinic Admin can finalize its own pending record'
  )
END;
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', true);
SELECT set_config('request.jwt.claims', '{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","role":"authenticated"}', true);
SELECT CASE WHEN to_regprocedure('public.medsentry_revoke_certificate_verification(uuid)') IS NULL THEN
  ok(false, 'a clinic Admin cannot revoke a record from another clinic')
ELSE
  throws_ok(
    $$SELECT public.medsentry_revoke_certificate_verification(
      (SELECT verification_id FROM pg_temp.certificate_issue_results WHERE scenario = 'clinic-two-issued')
    )$$,
    '42501',
    NULL,
    'a clinic Admin cannot revoke a record from another clinic'
  )
END;
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee', true);
SELECT set_config('request.jwt.claims', '{"sub":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee","role":"authenticated"}', true);
SELECT CASE WHEN to_regprocedure('public.medsentry_revoke_certificate_verification(uuid)') IS NULL THEN
  ok(false, 'a clinic Admin can revoke a record in their clinic')
ELSE
  lives_ok(
    $$SELECT public.medsentry_revoke_certificate_verification(
      (SELECT verification_id FROM pg_temp.certificate_issue_results WHERE scenario = 'clinic-two-issued')
    )$$,
    'a clinic Admin can revoke a record in their clinic'
  )
END;
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', 'cccccccc-cccc-4ccc-8ccc-cccccccccccc', true);
SELECT set_config('request.jwt.claims', '{"sub":"cccccccc-cccc-4ccc-8ccc-cccccccccccc","role":"authenticated"}', true);
SELECT CASE WHEN to_regprocedure('public.medsentry_create_certificate_verification(text,date)') IS NULL THEN
  ok(false, 'an inactive profile cannot request an issuance')
ELSE
  throws_ok(
    $$SELECT * FROM public.medsentry_create_certificate_verification('Medical Certificate', DATE '2026-12-15')$$,
    '42501',
    NULL,
    'an inactive profile cannot request an issuance'
  )
END;

SELECT set_config('request.jwt.claim.sub', 'dddddddd-dddd-4ddd-8ddd-dddddddddddd', true);
SELECT set_config('request.jwt.claims', '{"sub":"dddddddd-dddd-4ddd-8ddd-dddddddddddd","role":"authenticated"}', true);
SELECT CASE WHEN to_regprocedure('public.medsentry_create_certificate_verification(text,date)') IS NULL THEN
  ok(false, 'a profile without a configured license cannot request an issuance')
ELSE
  throws_ok(
    $$SELECT * FROM public.medsentry_create_certificate_verification('Medical Certificate', DATE '2026-12-15')$$,
    '42501',
    NULL,
    'a profile without a configured license cannot request an issuance'
  )
END;

SELECT set_config('request.jwt.claim.sub', 'ffffffff-ffff-4fff-8fff-ffffffffffff', true);
SELECT set_config('request.jwt.claims', '{"sub":"ffffffff-ffff-4fff-8fff-ffffffffffff","role":"authenticated"}', true);
SELECT CASE WHEN to_regprocedure('public.medsentry_create_certificate_verification(text,date)') IS NULL THEN
  ok(false, 'an unassigned Super Admin cannot request an issuance')
ELSE
  throws_ok(
    $$SELECT * FROM public.medsentry_create_certificate_verification('Medical Certificate', DATE '2026-12-15')$$,
    '42501',
    NULL,
    'an unassigned Super Admin cannot request an issuance'
  )
END;
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
