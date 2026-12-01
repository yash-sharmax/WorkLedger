-- Work Ledger v2c (1 Dec 2026) — DELTA to run on the live DB.
-- Run this in the Supabase dashboard SQL editor (project "hajiri-pagar").
-- Safe to run more than once (idempotent).
--
-- What it adds:
--   1. workers.pay_type ('daily' / 'monthly', default 'daily') and
--      workers.monthly_salary (₹ / month, null for daily workers).
--      Every existing worker stays 'daily' with their current rate.
--   2. attendance.day_type ('full' / 'half', null for daily workers
--      and for rows made before this column existed) and
--      attendance.ot_hours (manually entered OT hours for the day,
--      monthly workers only, default 0).
-- No data is changed or deleted. RLS on attendance is untouched.

-- 1. Pay type on workers.
ALTER TABLE public.workers
  ADD COLUMN IF NOT EXISTS pay_type text NOT NULL DEFAULT 'daily';

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'workers_pay_type_check'
  ) THEN
    ALTER TABLE public.workers
      ADD CONSTRAINT workers_pay_type_check
      CHECK (pay_type IN ('daily', 'monthly'));
  END IF;
END $$;

ALTER TABLE public.workers
  ADD COLUMN IF NOT EXISTS monthly_salary numeric;

-- 2. Day marking + manual OT hours on attendance.
ALTER TABLE public.attendance
  ADD COLUMN IF NOT EXISTS day_type text;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'attendance_day_type_check'
  ) THEN
    ALTER TABLE public.attendance
      ADD CONSTRAINT attendance_day_type_check
      CHECK (day_type IS NULL OR day_type IN ('full', 'half'));
  END IF;
END $$;

ALTER TABLE public.attendance
  ADD COLUMN IF NOT EXISTS ot_hours numeric NOT NULL DEFAULT 0;
