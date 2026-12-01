# create-worker-login Edge Function

Creates a worker login account **pre-confirmed** (no verification email,
no verification step for the worker). Only needed if Supabase email
confirmation is ever switched ON. With confirmation OFF (the current
setting) the app creates worker accounts directly via GoTrue and never
calls this function.

## Deploy (only when needed — NOT required for the current OFF setting)

From the repo root, with the Supabase CLI logged in:

```bash
# 1. Link the project (once)
supabase link --project-ref bsbmawulhfzuoiogfojx

# 2. Set the service_role key as a function secret (get it from
#    Supabase dashboard → Settings → API → service_role key).
#    NEVER put this key in the app or in git.
supabase secrets set SUPABASE_SERVICE_ROLE_KEY=<service_role key>

# 3. Deploy
supabase functions deploy create-worker-login
```

## After deploying

Tell the app to use it: in `lib/data_service.dart`, `createWorker`
would call this function (POST with the manager's session JWT) instead
of the direct GoTrue signup when the project has confirmation ON. The
function verifies the caller is a signed-in manager (`profiles.role =
'manager') before creating anything — this needs the manager to be able
to read their own `profiles` row (the existing own-profile read policy
covers this; if the call returns 403 for a real manager, check that
policy first).

## Test

```bash
# As the manager, from a signed-in session (get the JWT from the app):
curl -X POST \
  https://bsbmawulhfzuoiogfojx.supabase.co/functions/v1/create-worker-login \
  -H "Authorization: Bearer <manager JWT>" \
  -H "Content-Type: application/json" \
  -d '{"email":"w9999999999@workledger.local","password":"01012026","display_name":"Test Worker"}'
# Expect: {"id":"<uuid>"}
```

Then delete the test auth user from the Supabase dashboard
(Authentication → Users) — the function itself never deletes anything.
