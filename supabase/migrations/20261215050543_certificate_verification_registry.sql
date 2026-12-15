CREATE SEQUENCE public.certificate_verification_number_seq AS bigint START WITH 1;
REVOKE ALL ON SEQUENCE public.certificate_verification_number_seq FROM PUBLIC, anon, authenticated;

CREATE TABLE public.certificate_verifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  certificate_number text NOT NULL UNIQUE,
  certificate_type text NOT NULL CHECK (certificate_type = 'Medical Certificate'),
  clinic_id uuid NOT NULL REFERENCES public.clinics(id) ON DELETE RESTRICT,
  issuer_user_id uuid NOT NULL,
  issuer_name text NOT NULL,
  issuer_license text NOT NULL,
  issue_date date NOT NULL,
  verification_token uuid NOT NULL UNIQUE DEFAULT gen_random_uuid(),
  status text NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'issued', 'revoked', 'expired')),
  created_at timestamptz NOT NULL DEFAULT now(),
  pending_expires_at timestamptz NOT NULL DEFAULT (now() + interval '24 hours'),
  issued_at timestamptz,
  revoked_at timestamptz,
  revoked_by uuid,
  CONSTRAINT certificate_verifications_lifecycle_check CHECK (
    (status IN ('pending', 'expired') AND issued_at IS NULL AND revoked_at IS NULL AND revoked_by IS NULL) OR
    (status = 'issued' AND issued_at IS NOT NULL AND revoked_at IS NULL AND revoked_by IS NULL) OR
    (status = 'revoked' AND issued_at IS NOT NULL AND revoked_at IS NOT NULL AND revoked_by IS NOT NULL)
  )
);

CREATE INDEX certificate_verifications_clinic_created_idx
  ON public.certificate_verifications (clinic_id, created_at DESC);

ALTER TABLE public.certificate_verifications ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.certificate_verifications FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.certificate_verifications TO service_role;

CREATE OR REPLACE FUNCTION public.medsentry_create_certificate_verification(
  p_certificate_type text,
  p_issue_date date
)
RETURNS TABLE (
  verification_id uuid,
  certificate_number text,
  verification_token uuid,
  issuer_user_id uuid
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_actor record;
  v_clinic_name text;
  v_certificate_number text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required'
      USING ERRCODE = '42501';
  END IF;

  SELECT u.id, u.clinic_id, u.role, u.is_active,
         NULLIF(btrim(u.license_number), '') AS license_number,
         btrim(concat_ws(' ', u.first_name, u.last_name)) AS full_name
  INTO v_actor
  FROM public.users AS u
  WHERE u.auth_user_id = (SELECT auth.uid());

  IF NOT FOUND
     OR v_actor.is_active IS DISTINCT FROM true
     OR v_actor.role NOT IN ('admin', 'staff')
     OR v_actor.clinic_id IS NULL
     OR v_actor.license_number IS NULL
     OR v_actor.full_name = '' THEN
    RAISE EXCEPTION 'Active clinic staff with a configured license are required'
      USING ERRCODE = '42501';
  END IF;

  SELECT c.name
  INTO v_clinic_name
  FROM public.clinics AS c
  WHERE c.id = v_actor.clinic_id
    AND c.status = 'active';

  IF NOT FOUND OR v_clinic_name IS NULL THEN
    RAISE EXCEPTION 'An active clinic assignment is required'
      USING ERRCODE = '42501';
  END IF;

  IF p_certificate_type IS DISTINCT FROM 'Medical Certificate'
     OR p_issue_date IS NULL THEN
    RAISE EXCEPTION 'Invalid certificate issuance request'
      USING ERRCODE = '22023';
  END IF;

  UPDATE public.certificate_verifications AS cv
  SET status = 'expired'
  WHERE cv.status = 'pending'
    AND cv.pending_expires_at <= clock_timestamp();

  v_certificate_number :=
    'CERT-' || to_char(p_issue_date, 'YYYY') || '-' ||
    lpad(nextval('public.certificate_verification_number_seq')::text, 8, '0');

  RETURN QUERY
  INSERT INTO public.certificate_verifications AS cv (
    certificate_number,
    certificate_type,
    clinic_id,
    issuer_user_id,
    issuer_name,
    issuer_license,
    issue_date
  )
  VALUES (
    v_certificate_number,
    p_certificate_type,
    v_actor.clinic_id,
    v_actor.id,
    v_actor.full_name,
    v_actor.license_number,
    p_issue_date
  )
  RETURNING cv.id, cv.certificate_number, cv.verification_token, cv.issuer_user_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.medsentry_finalize_certificate_verification(
  p_verification_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_actor record;
  v_certificate public.certificate_verifications%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required'
      USING ERRCODE = '42501';
  END IF;

  SELECT u.id, u.clinic_id, u.role, u.is_active
  INTO v_actor
  FROM public.users AS u
  WHERE u.auth_user_id = (SELECT auth.uid());

  IF NOT FOUND
     OR v_actor.is_active IS DISTINCT FROM true
     OR v_actor.role NOT IN ('admin', 'staff')
     OR v_actor.clinic_id IS NULL THEN
    RAISE EXCEPTION 'Active clinic staff are required'
      USING ERRCODE = '42501';
  END IF;

  SELECT cv.*
  INTO v_certificate
  FROM public.certificate_verifications AS cv
  WHERE cv.id = p_verification_id
  FOR UPDATE;

  IF NOT FOUND
     OR v_certificate.clinic_id <> v_actor.clinic_id
     OR v_certificate.issuer_user_id <> v_actor.id THEN
    RAISE EXCEPTION 'Only the original issuer can finalize this certificate'
      USING ERRCODE = '42501';
  END IF;

  IF v_certificate.status <> 'pending'
     OR v_certificate.pending_expires_at <= clock_timestamp() THEN
    RAISE EXCEPTION 'Certificate is not an unexpired pending issuance'
      USING ERRCODE = '55000';
  END IF;

  UPDATE public.certificate_verifications AS cv
  SET status = 'issued',
      issued_at = clock_timestamp()
  WHERE cv.id = p_verification_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.medsentry_revoke_certificate_verification(
  p_verification_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_actor record;
  v_certificate public.certificate_verifications%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required'
      USING ERRCODE = '42501';
  END IF;

  SELECT u.id, u.clinic_id, u.role, u.is_active
  INTO v_actor
  FROM public.users AS u
  WHERE u.auth_user_id = (SELECT auth.uid());

  IF NOT FOUND
     OR v_actor.is_active IS DISTINCT FROM true
     OR v_actor.role NOT IN ('admin', 'staff')
     OR v_actor.clinic_id IS NULL THEN
    RAISE EXCEPTION 'Active clinic staff are required'
      USING ERRCODE = '42501';
  END IF;

  SELECT cv.*
  INTO v_certificate
  FROM public.certificate_verifications AS cv
  WHERE cv.id = p_verification_id
  FOR UPDATE;

  IF NOT FOUND
     OR v_certificate.clinic_id <> v_actor.clinic_id
     OR NOT (
       v_actor.role = 'admin'
       OR v_certificate.issuer_user_id = v_actor.id
     ) THEN
    RAISE EXCEPTION 'Only the clinic Admin or original issuer can revoke this certificate'
      USING ERRCODE = '42501';
  END IF;

  IF v_certificate.status <> 'issued' THEN
    RAISE EXCEPTION 'Only an issued certificate can be revoked'
      USING ERRCODE = '55000';
  END IF;

  UPDATE public.certificate_verifications AS cv
  SET status = 'revoked',
      revoked_at = clock_timestamp(),
      revoked_by = v_actor.id
  WHERE cv.id = p_verification_id;

  INSERT INTO public.audit_logs (
    clinic_id,
    user_id,
    action,
    entity_type,
    entity_id,
    old_values,
    new_values
  )
  VALUES (
    v_certificate.clinic_id,
    v_actor.id,
    'REVOKE_CERTIFICATE',
    'certificate_verification',
    v_certificate.id::text,
    jsonb_build_object('status', v_certificate.status),
    jsonb_build_object('status', 'revoked')
  );
END;
$$;

REVOKE ALL ON FUNCTION public.medsentry_create_certificate_verification(text, date)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.medsentry_finalize_certificate_verification(uuid)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.medsentry_revoke_certificate_verification(uuid)
  FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.medsentry_create_certificate_verification(text, date)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.medsentry_finalize_certificate_verification(uuid)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.medsentry_revoke_certificate_verification(uuid)
  TO authenticated;