-- Work Ledger v2: mobile worker login, worker documents (Cloudinary),
-- manager profile mobile.
-- Run this in the Supabase dashboard SQL editor (project "hajiri-pagar").
-- Safe to run more than once (idempotent).
--
-- What it adds:
--   1. workers: a worker can read their own worker row matched by their
--      login account id (auth_user_id) — needed for mobile-only workers,
--      who have no email on their worker row.
--   2. workers: unique mobile per owner (mobile is now the worker's
--      login identifier, so it must be unambiguous).
--   3. verify_worker_login(mobile, joining_date): SECURITY DEFINER
--      function that returns the worker row (id, name, login email)
--      ONLY on an exact mobile + joining-date match. Anonymous callers
--      can never list workers through it — a wrong guess returns
--      nothing. The app signs the worker in with the returned login
--      email + the joining date as the password (GoTrue session).
--   4. worker_documents: Cloudinary file URLs for a worker's documents
--      (e.g. Aadhaar). The managing manager can write; the worker can
--      read their own.
--   5. profiles: mobile column (manager's mobile, editable in Profile).

-- 1. A worker can read their own worker row (matched by login account).
DROP POLICY IF EXISTS "workers readable by own auth id" ON public.workers;
CREATE POLICY "workers readable by own auth id"
  ON public.workers FOR SELECT
  USING (auth_user_id = auth.uid());

-- 2. One mobile number = one worker per manager.
CREATE UNIQUE INDEX IF NOT EXISTS workers_owner_mobile_unique
  ON public.workers (owner_id, mobile)
  WHERE mobile IS NOT NULL;

-- The login address used for a worker's GoTrue account. Stored
-- separately from email/mobile so the manager can change a worker's
-- mobile number later without breaking their login: the login check
-- matches the CURRENT mobile + joining date, but signs in with the
-- login address saved here at creation time.
ALTER TABLE public.workers
  ADD COLUMN IF NOT EXISTS login_email text;

UPDATE public.workers
  SET login_email = COALESCE(
    NULLIF(lower(email), ''),
    CASE WHEN mobile IS NOT NULL AND mobile <> ''
      THEN 'w' || mobile || '@workledger.local'
      ELSE NULL END
  )
  WHERE login_email IS NULL;

-- 3. Mobile + joining-date login check. SECURITY DEFINER so anonymous
--    callers can run it, but it returns a row ONLY on an exact match.
CREATE OR REPLACE FUNCTION public.verify_worker_login(
  p_mobile text,
  p_joining_date text
)
RETURNS TABLE (worker_id uuid, worker_name text, login_email text)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  -- Reject anything that is not a 10-digit Indian mobile / 8-digit date.
  IF p_mobile IS NULL OR p_mobile !~ '^[6-9][0-9]{9}$' THEN
    RETURN;
  END IF;
  IF p_joining_date IS NULL OR p_joining_date !~ '^[0-9]{8}$' THEN
    RETURN;
  END IF;
  RETURN QUERY
  SELECT
    w.id,
    w.name,
    COALESCE(
      w.login_email,
      CASE
        WHEN w.email IS NOT NULL AND w.email <> ''
          THEN lower(w.email)
        ELSE 'w' || w.mobile || '@workledger.local'
      END
    )
  FROM public.workers w
  WHERE w.mobile = p_mobile
    AND w.joining_date = to_date(p_joining_date, 'DDMMYYYY')
    AND w.is_active = true
  LIMIT 1;
END;
$$;

GRANT EXECUTE ON FUNCTION public.verify_worker_login(text, text)
  TO anon, authenticated;

-- 4. Worker documents (Cloudinary URLs).
CREATE TABLE IF NOT EXISTS public.worker_documents (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  worker_id uuid NOT NULL REFERENCES public.workers(id) ON DELETE CASCADE,
  doc_type text NOT NULL DEFAULT 'aadhaar',
  file_url text NOT NULL,
  uploaded_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.worker_documents ENABLE ROW LEVEL SECURITY;

-- Raw-SQL tables get NO privileges by default: without these GRANTs
-- PostgREST answers every worker_documents query with 42501
-- ("permission denied for table worker_documents") and the worker
-- profile screen cannot load at all. The RLS policies above still
-- decide WHICH rows each user may see.
GRANT SELECT, INSERT, UPDATE, DELETE
  ON public.worker_documents TO anon, authenticated;

-- The managing manager can see, add and remove their workers' documents.
DROP POLICY IF EXISTS "managers manage own workers documents"
  ON public.worker_documents;
CREATE POLICY "managers manage own workers documents"
  ON public.worker_documents FOR ALL
  USING (EXISTS (
    SELECT 1 FROM public.workers w
    WHERE w.id = worker_documents.worker_id
      AND w.owner_id = auth.uid()
  ))
  WITH CHECK (EXISTS (
    SELECT 1 FROM public.workers w
    WHERE w.id = worker_documents.worker_id
      AND w.owner_id = auth.uid()
  ));

-- A worker can read their own documents.
DROP POLICY IF EXISTS "workers read own documents"
  ON public.worker_documents;
CREATE POLICY "workers read own documents"
  ON public.worker_documents FOR SELECT
  USING (EXISTS (
    SELECT 1 FROM public.workers w
    WHERE w.id = worker_documents.worker_id
      AND w.auth_user_id = auth.uid()
  ));

CREATE INDEX IF NOT EXISTS worker_documents_worker_id_idx
  ON public.worker_documents (worker_id);

-- 5. Manager's mobile number on their profile.
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS mobile text;

-- 6. Worker's profile photo (Cloudinary URL). Optional — a worker
--    without a photo works exactly the same.
ALTER TABLE public.workers
  ADD COLUMN IF NOT EXISTS photo_url text;

-- 7. Delete a worker and all of their records in one step.
--    Deleting a worker row directly is refused by the
--    profiles.worker_id foreign key (no cascade) once the worker has
--    signed in — their profiles row links to the worker row, and the
--    manager cannot delete another user's profiles row through RLS
--    (live test #5: worker delete failed 3x; the manager "delete
--    anyway" path failed with the linked-logins refusal for the same
--    reason). This SECURITY DEFINER function checks the caller owns
--    the worker, then removes the documents, attendance, advances,
--    payments and profiles link before the worker row itself. The
--    worker's GoTrue login itself is NOT removed (only an admin can
--    remove logins in the dashboard); it is left with no data.
CREATE OR REPLACE FUNCTION public.delete_worker(p_worker_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_owner uuid;
BEGIN
  SELECT owner_id INTO v_owner FROM public.workers WHERE id = p_worker_id;
  IF v_owner IS NULL THEN
    RETURN;
  END IF;
  IF v_owner <> auth.uid() THEN
    RAISE EXCEPTION 'not authorized';
  END IF;
  DELETE FROM public.worker_documents WHERE worker_id = p_worker_id;
  DELETE FROM public.attendance WHERE worker_id = p_worker_id;
  DELETE FROM public.advances WHERE worker_id = p_worker_id;
  DELETE FROM public.payments WHERE worker_id = p_worker_id;
  DELETE FROM public.profiles WHERE worker_id = p_worker_id;
  DELETE FROM public.workers WHERE id = p_worker_id;
END;
$$;

GRANT EXECUTE ON FUNCTION public.delete_worker(uuid) TO authenticated;
