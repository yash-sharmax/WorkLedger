# YS STORE — Supabase setup (exact steps)

Do this once, in the Supabase Dashboard (https://supabase.com/dashboard).
Everything below is a dashboard click — no code changes needed afterwards.

## 0. Which organisation? (important)

- The **pimatrix** Supabase org already has **2 free projects — it is FULL**.
  A new project cannot be created there.
- **Create a NEW free organisation** in the same Supabase account
  (Dashboard → top-left org switcher → "New organization", name it e.g.
  `YS Labs`). A new org gets its own free tier.
- Do NOT use the `ysprojects` org (that one belongs to Staff Manager) —
  the store gets its own org and its own project, so nothing existing
  is touched.

## 1. Create the project

1. In the new org, click **New project**.
2. Name: `ys-store`
3. Database password: click **Generate** and save it in Bitwarden
   (entry name e.g. `supabase-ys-store-db`).
4. Region: **Mumbai (ap-south-1)** — same region as the other projects.
5. Click **Create new project** and wait until it is ready.

## 2. Run the SQL

1. Left menu → **SQL Editor** → **New query**.
2. Open the file `supabase/ys-store.sql` from this repo, copy the
   WHOLE file, paste it into the query box, click **Run**.
3. It must finish with no errors. It creates:
   - tables `profiles`, `apps`, `reviews` (+ RLS policies),
   - a trigger that creates a profile row on every signup,
   - a public Storage bucket `app-icons`,
   - the 3 seed apps (Life Game, MathMitra, Staff Manager) with real
     links, versions and sizes. No ratings/reviews are seeded — those
     only ever come from real users.
4. Check: **Table Editor** → `apps` shows 3 rows;
   **Storage** → bucket `app-icons` exists and is public.

## 3. Auth settings (email + password)

1. Left menu → **Authentication** → **Providers** → **Email**:
   make sure it is **Enabled** and **Confirm email is ON**
   (users must verify their email before they can log in).
2. Left menu → **Authentication** → **URL Configuration**:
   - **Site URL:** `https://www.yslabs.xyz`
   - **Redirect URLs** — add all of these:
     - `https://www.yslabs.xyz/store/auth.html`
     - `https://www.yslabs.xyz/store/admin/`
     - `https://www.yslabs.xyz/store/app.html`
     - `https://www.yslabs.xyz/`
   - Save.

## 4. Copy the keys — and hand them to Jhanvi

1. Left menu → **Settings** → **API**.
2. Copy these two values and send them to Jhanvi:
   - **Project URL** (looks like `https://<ref>.supabase.co`)
   - **anon public key** (the `anon` key under "Project API keys")
3. **NEVER share the `service_role` key** — it is not needed for the
   store and must never go into the website code.

Jhanvi puts the two values into `build/web/store/config.js`
(Phase 2), then verifies live: store loads apps from Supabase,
signup/login/review works, and the admin panel adds an app with
no code change.

## 5. Make Yash the admin (after he signs up)

1. Yash signs up at https://www.yslabs.xyz/store/auth.html with
   `themysterioususerx@gmail.com` and clicks the verification link
   in his email.
2. Then, in **SQL Editor**, run this once:
   ```sql
   update public.profiles set is_admin = true
   where id = (select id from auth.users where email = 'themysterioususerx@gmail.com');
   ```
3. He can then open https://www.yslabs.xyz/store/admin/ and manage apps
   and reviews.

## Free-tier notes

- Free tier = 2 projects per organisation (that is why a new org
  was needed) and 500 MB database — plenty for a store.
- Auth emails on the free tier are rate-limited; fine for a small
  store. If verification emails ever stop arriving, a custom SMTP
  sender can be added later under Authentication → Settings.
- If the project is paused for inactivity (free tier), it can be
  restored free from the dashboard — data is kept.
