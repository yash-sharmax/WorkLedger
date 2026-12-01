// Creates a worker login account PRE-CONFIRMED, using the service_role
// key. Used ONLY by the manager's app when creating a worker, and ONLY
// when email confirmation is switched ON in the project. With
// confirmation OFF (the current setting) the app creates the account
// directly via GoTrue and never calls this function.
//
// Why it exists: a client using the anon key cannot auto-confirm an
// account. With confirmation ON, a GoTrue signup returns the user with
// confirmation_sent_at and no session, so the worker could not log in
// until someone confirmed them. This function creates the account with
// email_confirm: true, so the worker logs in immediately with mobile
// number + joining date — no verification step for the worker, ever.
//
// SECURITY: the function verifies the caller is a signed-in manager
// (profiles.role = 'manager') before doing anything. The service_role
// key never leaves the server — it is a function secret, never shipped
// in the app.
//
// Request (POST, Authorization: Bearer <manager JWT>):
//   { "email": "w9876543210@workledger.local", "password": "01012026",
//     "display_name": "Worker Name" }
// Response 200: { "id": "<auth user id>" }
// Response 4xx: { "error": "<message>" }

import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

function json(body: unknown, status: number) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  try {
    const authHeader = req.headers.get("Authorization");
    if (authHeader == null || authHeader === "") {
      return json({ error: "Missing authorization" }, 401);
    }
    const url = Deno.env.get("SUPABASE_URL");
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (url == null || anonKey == null || serviceKey == null) {
      return json({ error: "Function is not configured" }, 500);
    }

    // Verify the caller is a signed-in manager.
    const caller = createClient(url, anonKey, {
      global: { headers: { Authorization: authHeader } },
    });
    const {
      data: { user },
      error: userErr,
    } = await caller.auth.getUser();
    if (userErr != null || user == null) {
      return json({ error: "Not signed in" }, 401);
    }
    const { data: profile } = await caller
      .from("profiles")
      .select("role")
      .eq("id", user.id)
      .single();
    if (profile?.role !== "manager") {
      return json(
        { error: "Only a manager can create worker logins" },
        403,
      );
    }

    const { email, password, display_name } = await req.json();
    if (email == null || email === "" || password == null || password === "") {
      return json({ error: "email and password are required" }, 400);
    }

    const admin = createClient(url, serviceKey);
    const { data, error } = await admin.auth.admin.createUser({
      email,
      password,
      email_confirm: true,
      user_metadata: {
        display_name: display_name ?? "Worker",
        role: "worker",
      },
    });
    if (error != null) throw error;
    return json({ id: data.user.id }, 200);
  } catch (e) {
    return json({ error: String((e as Error)?.message ?? e) }, 400);
  }
});
