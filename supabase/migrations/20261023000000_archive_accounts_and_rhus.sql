-- Deleting a user account or an RHU now moves it to the Archive, from where
-- it can be restored or deleted permanently. Archived rows are also inactive,
-- so an archived account cannot sign in.
ALTER TABLE public.users ADD COLUMN IF NOT EXISTS archived_at timestamptz;
ALTER TABLE public.clinics ADD COLUMN IF NOT EXISTS archived_at timestamptz;

-- The account update gains an optional archive flag: NULL leaves it as is
-- (older app versions), true archives, false restores.
DROP FUNCTION IF EXISTS public.medsentry_update_user_account(uuid, text, boolean, text, text, text, text, text, text);

CREATE OR REPLACE FUNCTION public.medsentry_update_user_account(
  target_user_id uuid,
  requested_role text,
  requested_active boolean,
  requested_first_name text,
  requested_last_name text,
  requested_license_number text,
  requested_specialization text,
  requested_contact_number text,
  requested_profile_image_url text DEFAULT NULL,
  requested_archived boolean DEFAULT NULL
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  actor_id uuid;
  actor_role text;
  actor_clinic_id uuid;
  target_clinic_id uuid;
  existing_role text;
  existing_active boolean;
  existing_archived boolean;
BEGIN
  actor_id := public.medsentry_current_user_id();
  actor_role := public.medsentry_current_role();
  actor_clinic_id := public.medsentry_current_clinic_id();
  IF actor_id IS NULL OR actor_role IS NULL THEN
    RAISE EXCEPTION 'active user session required' USING ERRCODE = '42501';
  END IF;
  IF requested_role IS NULL OR requested_role NOT IN ('super_admin', 'admin', 'staff') THEN
    RAISE EXCEPTION 'invalid role' USING ERRCODE = '22023';
  END IF;

  SELECT role, is_active, archived_at IS NOT NULL, clinic_id
  INTO existing_role, existing_active, existing_archived, target_clinic_id
  FROM public.users WHERE id = target_user_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'user profile not found' USING ERRCODE = 'P0002'; END IF;

  -- Permission checks: super_admin can edit any; admin can edit staff within
  -- their clinic and their own profile
  IF actor_role = 'admin' THEN
    IF target_clinic_id IS DISTINCT FROM actor_clinic_id THEN
      RAISE EXCEPTION 'cannot manage users from other clinics' USING ERRCODE = '42501';
    END IF;
    IF requested_role = 'super_admin' THEN
      RAISE EXCEPTION 'admin cannot promote to super_admin' USING ERRCODE = '42501';
    END IF;
    IF actor_id <> target_user_id AND existing_role <> 'staff' THEN
      RAISE EXCEPTION 'only a super administrator can manage administrator accounts' USING ERRCODE = '42501';
    END IF;
  ELSIF actor_role = 'staff' THEN
    IF actor_id <> target_user_id THEN
      RAISE EXCEPTION 'staff cannot edit other users' USING ERRCODE = '42501';
    END IF;
    IF requested_role IS DISTINCT FROM existing_role OR requested_active IS DISTINCT FROM existing_active THEN
      RAISE EXCEPTION 'staff cannot alter role or active status' USING ERRCODE = '42501';
    END IF;
    IF requested_archived IS NOT NULL AND requested_archived IS DISTINCT FROM existing_archived THEN
      RAISE EXCEPTION 'staff cannot archive accounts' USING ERRCODE = '42501';
    END IF;
  END IF;

  IF requested_archived IS TRUE AND actor_id = target_user_id THEN
    RAISE EXCEPTION 'you cannot archive your own account' USING ERRCODE = '42501';
  END IF;

  IF length(btrim(requested_first_name)) = 0 OR length(btrim(requested_last_name)) = 0 THEN
    RAISE EXCEPTION 'first and last name are required' USING ERRCODE = '22023';
  END IF;

  -- Photos are stored inline as image data URLs; the app shrinks them first.
  IF requested_profile_image_url IS NOT NULL AND (
    requested_profile_image_url NOT LIKE 'data:image/%'
    OR length(requested_profile_image_url) > 1000000
  ) THEN
    RAISE EXCEPTION 'invalid profile photo' USING ERRCODE = '22023';
  END IF;

  UPDATE public.users
  SET role = requested_role,
      -- An archived account never stays active.
      is_active = CASE WHEN requested_archived IS TRUE THEN false ELSE requested_active END,
      first_name = btrim(requested_first_name),
      last_name = btrim(requested_last_name),
      license_number = requested_license_number,
      specialization = requested_specialization,
      contact_number = requested_contact_number,
      profile_image_url = COALESCE(requested_profile_image_url, profile_image_url),
      archived_at = CASE
        WHEN requested_archived IS TRUE THEN COALESCE(archived_at, now())
        WHEN requested_archived IS FALSE THEN NULL
        ELSE archived_at
      END,
      updated_at = now()
  WHERE id = target_user_id;
END;
$$;

REVOKE ALL ON FUNCTION public.medsentry_update_user_account(uuid, text, boolean, text, text, text, text, text, text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.medsentry_update_user_account(uuid, text, boolean, text, text, text, text, text, text, boolean) TO authenticated;
