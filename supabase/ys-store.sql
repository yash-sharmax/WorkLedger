-- ============================================================
-- YS STORE backend — Supabase SQL
-- Run the WHOLE file once in the Supabase Dashboard → SQL Editor
-- (new project "ys-store", see SETUP.md for the exact steps).
-- Idempotent: safe to re-run; seed rows use ON CONFLICT DO NOTHING.
-- ============================================================

-- 1. Profiles — one row per auth user (name + age from signup).
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  name text not null default '',
  age int check (age is null or (age >= 1 and age <= 120)),
  is_admin boolean not null default false,
  created_at timestamptz not null default now()
);

-- 2. Apps — the store catalogue. Admin manages these from /store/admin/.
create table if not exists public.apps (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique,
  name text not null,
  tagline text not null default '',
  description text not null default '',
  category text not null default '',
  version text not null default '',
  icon_url text not null default '',
  web_url text not null default '',
  apk_url text,
  install_type text not null default 'web' check (install_type in ('web','apk','both')),
  -- visibility: public = everyone sees it;
  -- unlisted = hidden from the store listing/search, opens fine via direct link;
  -- subscribers = visible only to logged-in users.
  visibility text not null default 'public' check (visibility in ('public','unlisted','subscribers')),
  featured boolean not null default true,
  sort_order int not null default 0,
  size_mb numeric,
  age_rating text,
  features text[] not null default '{}',
  screenshots text[] not null default '{}',
  changelog text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- 3. Reviews — one per user per app (enforced by the unique key).
create table if not exists public.reviews (
  id uuid primary key default gen_random_uuid(),
  app_id uuid not null references public.apps(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  rating int not null check (rating >= 1 and rating <= 5),
  text text not null default '',
  hidden boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (app_id, user_id)
);

-- 4. Storage bucket for app icons uploaded from the admin panel.
insert into storage.buckets (id, name, public)
values ('app-icons', 'app-icons', true)
on conflict (id) do nothing;

-- 5. Keep updated_at fresh.
create or replace function public.set_updated_at() returns trigger as $$
begin new.updated_at = now(); return new; end;
$$ language plpgsql;
drop trigger if exists apps_updated_at on public.apps;
create trigger apps_updated_at before update on public.apps
  for each row execute function public.set_updated_at();
drop trigger if exists reviews_updated_at on public.reviews;
create trigger reviews_updated_at before update on public.reviews
  for each row execute function public.set_updated_at();

-- 6. Auto-create a profile when a user signs up
--    (name + age come from the signup form, stored in user_metadata).
create or replace function public.handle_new_user() returns trigger as $$
begin
  insert into public.profiles (id, name, age)
  values (
    new.id,
    coalesce(new.raw_user_meta_data->>'name', ''),
    (new.raw_user_meta_data->>'age')::int
  )
  on conflict (id) do nothing;
  return new;
end;
$$ language plpgsql security definer;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- 7. Row Level Security.
alter table public.profiles enable row level security;
alter table public.apps enable row level security;
alter table public.reviews enable row level security;

-- Profiles: anyone may read (review pages need reviewer names);
-- a user may only insert/update their own row. Age is collected at
-- signup but never displayed publicly by the store pages.
drop policy if exists "profiles public read" on public.profiles;
create policy "profiles public read" on public.profiles for select using (true);
drop policy if exists "profiles insert own" on public.profiles;
create policy "profiles insert own" on public.profiles for insert with check (auth.uid() = id);
drop policy if exists "profiles update own" on public.profiles;
create policy "profiles update own" on public.profiles for update
  using (auth.uid() = id) with check (auth.uid() = id);

-- Apps: public + unlisted are readable by anyone (unlisted = not listed,
-- but openable via direct link — same idea as an unlisted video);
-- subscribers-only rows are readable only when logged in.
-- Only the admin may insert/update/delete apps.
drop policy if exists "apps public read" on public.apps;
create policy "apps public read" on public.apps for select using (
  visibility = 'public'
  or visibility = 'unlisted'
  or (visibility = 'subscribers' and auth.uid() is not null)
);
drop policy if exists "apps admin all" on public.apps;
create policy "apps admin all" on public.apps for all using (
  exists (select 1 from public.profiles p where p.id = auth.uid() and p.is_admin)
) with check (
  exists (select 1 from public.profiles p where p.id = auth.uid() and p.is_admin)
);

-- Reviews: everyone reads visible (hidden = false) reviews;
-- the admin reads all, including hidden ones.
-- A logged-in user may insert/update/delete only their own review.
drop policy if exists "reviews public read" on public.reviews;
create policy "reviews public read" on public.reviews for select using (hidden = false);
drop policy if exists "reviews admin read all" on public.reviews;
create policy "reviews admin read all" on public.reviews for select using (
  exists (select 1 from public.profiles p where p.id = auth.uid() and p.is_admin)
);
drop policy if exists "reviews insert own" on public.reviews;
create policy "reviews insert own" on public.reviews for insert with check (auth.uid() = user_id);
drop policy if exists "reviews update own" on public.reviews;
create policy "reviews update own" on public.reviews for update
  using (auth.uid() = user_id) with check (auth.uid() = user_id);
drop policy if exists "reviews delete own" on public.reviews;
create policy "reviews delete own" on public.reviews for delete using (auth.uid() = user_id);
drop policy if exists "reviews admin all" on public.reviews;
create policy "reviews admin all" on public.reviews for all using (
  exists (select 1 from public.profiles p where p.id = auth.uid() and p.is_admin)
) with check (
  exists (select 1 from public.profiles p where p.id = auth.uid() and p.is_admin)
);

-- Storage: anyone may read icons; only the admin may upload/change/delete.
drop policy if exists "app-icons public read" on storage.objects;
create policy "app-icons public read" on storage.objects for select using (bucket_id = 'app-icons');
drop policy if exists "app-icons admin upload" on storage.objects;
create policy "app-icons admin upload" on storage.objects for insert with check (
  bucket_id = 'app-icons'
  and exists (select 1 from public.profiles p where p.id = auth.uid() and p.is_admin)
);
drop policy if exists "app-icons admin update" on storage.objects;
create policy "app-icons admin update" on storage.objects for update using (
  bucket_id = 'app-icons'
  and exists (select 1 from public.profiles p where p.id = auth.uid() and p.is_admin)
) with check (bucket_id = 'app-icons');
drop policy if exists "app-icons admin delete" on storage.objects;
create policy "app-icons admin delete" on storage.objects for delete using (
  bucket_id = 'app-icons'
  and exists (select 1 from public.profiles p where p.id = auth.uid() and p.is_admin)
);

-- 8. Seed data — the 3 live apps. REAL data only:
--    names, versions, categories, links and APK sizes as they are today.
--    Ratings/reviews are NOT seeded — they only ever come from real users.
--    Changelog is left empty (no verified changelog yet) so the
--    "What's new" section stays hidden until the admin adds one.
--    age_rating is left empty (not verified) and is not shown.
insert into public.apps
  (slug, name, tagline, description, category, version, icon_url, web_url, apk_url,
   install_type, visibility, featured, sort_order, size_mb, age_rating, features, screenshots, changelog)
values
  ('lifegame', 'Life Game', 'Small steps, every day.',
   'Turn your everyday habits into a game. Tick off a habit to earn XP, build your streak, and climb from Recruit to Legend.',
   'Simulation · Casual', 'v2.11.7', '/hub/lifegame-icon.jpg',
   'https://www.yslabs.xyz/lifegame',
   'https://github.com/yash-sharmax/lifegame/releases/download/apk-latest/app-release.apk',
   'web', 'public', true, 1, 62, null,
   array['Daily habits', 'XP & levels', 'Streaks', 'Leaderboard', 'Challenge mode'],
   array['/shots/lifegame/home.jpg', '/shots/lifegame/login.jpg', '/shots/lifegame/profile.jpg', '/shots/lifegame/signup.jpg'],
   null),
  ('mathmitra', 'MathMitra', 'Every maths formula. One app.',
   'A free formula app for first-year engineering students — a growing library of formulas with meanings, symbols and solved examples, plus an AI Tutor.',
   'Education · Learning', 'v1.2.4', '/hub/mathmitra-icon.png',
   'https://www.yslabs.xyz/MathMitra',
   'https://github.com/yash-sharmax/maths-formula-flutter/releases/download/apk-latest/app-release.apk',
   'web', 'public', true, 2, 60, null,
   array['291 formulas', 'AI Tutor', 'Solved examples'],
   array['/shots/mathmitra/home.jpg', '/shots/mathmitra/browse.jpg', '/shots/mathmitra/add.jpg', '/shots/mathmitra/ai-tutor.jpg', '/shots/mathmitra/ai-tutor-key.jpg', '/shots/mathmitra/ai-tutor-login.jpg', '/shots/mathmitra/drawer.jpg', '/shots/mathmitra/more.jpg'],
   null),
  ('staff-manager', 'Staff Manager', 'Attendance, salary & payments — in one place.',
   'Daily attendance, salary and payment tracking for small teams — a manager app and a worker app in one, with daily and monthly pay and Excel export.',
   'Productivity · Business', 'v3.0.0', '/hub/staffmanager-icon.png',
   'https://www.yslabs.xyz/staffmanager/',
   'https://github.com/yash-sharmax/WorkLedger/releases/download/apk-latest/app-release.apk',
   'apk', 'public', true, 3, 60, null,
   array['Daily & monthly pay', 'Excel export', 'Attendance tracking'],
   array[]::text[],
   null)
on conflict (slug) do nothing;

-- 9. AFTER Yash signs up (themysterioususerx@gmail.com), make him admin:
--    Run this in the SQL Editor once his account exists:
--    update public.profiles set is_admin = true
--    where id = (select id from auth.users where email = 'themysterioususerx@gmail.com');
