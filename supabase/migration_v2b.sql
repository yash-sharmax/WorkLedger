-- Work Ledger v2 fix (1 Dec 2026) — DELTA to run on the live DB.
-- migration_v2.sql was already run once (1 Dec 14:26 IST) BEFORE these
-- two statements were added to it, so run THIS file in the Supabase
-- dashboard SQL editor (project "hajiri-pagar") to apply them.
-- Safe to run more than once (idempotent).
--
-- What it fixes:
--   1. worker_documents had NO table privileges, so every query to it
--      answered 42501 ("permission denied for table
--      worker_documents") and the manager-side worker profile screen
--      failed for EVERY worker ("Could not load this worker"). The
--      worker's own home view never touches that table, which is why
--      it kept working.
--   2. Deleting a worker was refused by the profiles.worker_id foreign
--      key (no cascade) once the worker had signed in. The
--      delete_worker function below removes the worker and all of
--      their records in one step (the manager cannot delete another
--      user's profiles row through RLS). The worker's GoTrue login
--      itself is NOT removed — an admin removes it in the dashboard.

-- 1. Table privileges for worker_documents.
GRANT SELECT, INSERT, UPDATE, DELETE
  ON public.worker_documents TO anon, authenticated;

-- 2. Delete a worker and all of their records in one step.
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
