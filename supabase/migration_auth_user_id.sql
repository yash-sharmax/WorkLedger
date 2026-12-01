-- Work Ledger: track the auth user id on each worker row.
-- Run this in the Supabase dashboard SQL editor (project "hajiri-pagar").
-- Safe to run more than once (idempotent).
--
-- Why: a worker's login account is created by the manager at worker
-- creation time, but the worker's profiles row only exists after the
-- worker signs in once. The manager-delete refusal used to look at
-- profiles, so a worker who never logged in was invisible and the
-- manager's data could be deleted while the worker's login stayed
-- orphaned. auth_user_id on the workers row is the reliable signal:
-- the app stores it at creation time (and backfills it on sign-in),
-- and this migration backfills workers created before the column
-- existed by matching their login email against auth.users.

ALTER TABLE public.workers
  ADD COLUMN IF NOT EXISTS auth_user_id uuid;

CREATE INDEX IF NOT EXISTS workers_auth_user_id_idx
  ON public.workers (auth_user_id);

-- Backfill existing workers by login email. (Runs as postgres in the
-- dashboard SQL editor, so auth.users is readable here.)
UPDATE public.workers w
  SET auth_user_id = u.id
  FROM auth.users u
  WHERE w.auth_user_id IS NULL
    AND u.email IS NOT NULL
    AND w.email IS NOT NULL
    AND lower(u.email) = lower(w.email);
