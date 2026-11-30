-- Work Ledger: role-based login (manager + worker).
-- Run this in the Supabase dashboard SQL editor (project "hajiri-pagar").
-- Safe to run more than once (idempotent).
--
-- What it adds:
--   workers: email, mobile, joining_date columns.
--   profiles: role ('manager' or 'worker') + worker_id (link to the
--   worker row this login belongs to, if any).
--   RLS: a worker can read their own worker row (matched by login email)
--   and their own attendance / advances / payments rows (matched through
--   profiles.worker_id). The existing owner-only policies are untouched.

ALTER TABLE public.workers
  ADD COLUMN IF NOT EXISTS email text,
  ADD COLUMN IF NOT EXISTS mobile text,
  ADD COLUMN IF NOT EXISTS joining_date date;

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS role text NOT NULL DEFAULT 'manager',
  ADD COLUMN IF NOT EXISTS worker_id uuid REFERENCES public.workers(id);

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'profiles_role_check'
  ) THEN
    ALTER TABLE public.profiles
      ADD CONSTRAINT profiles_role_check
      CHECK (role IN ('manager', 'worker'));
  END IF;
END $$;

CREATE INDEX IF NOT EXISTS workers_email_idx ON public.workers (email);

-- A worker can read their own worker row (their login email matches).
DROP POLICY IF EXISTS "workers readable by own email" ON public.workers;
CREATE POLICY "workers readable by own email"
  ON public.workers FOR SELECT
  USING (auth.jwt() ->> 'email' = email);

-- A worker can read their own attendance rows.
DROP POLICY IF EXISTS "workers read own rows" ON public.attendance;
CREATE POLICY "workers read own rows"
  ON public.attendance FOR SELECT
  USING (EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = auth.uid() AND p.worker_id = attendance.worker_id
  ));

-- A worker can read their own advance rows.
DROP POLICY IF EXISTS "workers read own rows" ON public.advances;
CREATE POLICY "workers read own rows"
  ON public.advances FOR SELECT
  USING (EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = auth.uid() AND p.worker_id = advances.worker_id
  ));

-- A worker can read their own payment rows.
DROP POLICY IF EXISTS "workers read own rows" ON public.payments;
CREATE POLICY "workers read own rows"
  ON public.payments FOR SELECT
  USING (EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = auth.uid() AND p.worker_id = payments.worker_id
  ));
