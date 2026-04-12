// ===========================================================================
// delete-account Edge Function
// ---------------------------------------------------------------------------
// Purpose:
//   Fully delete the caller's account, including the underlying auth.users row
//   which cannot be removed from a client JWT. This function runs with the
//   service_role key (injected via the SUPABASE_SERVICE_ROLE_KEY secret) and
//   MUST only delete the currently authenticated user's own account.
//
// Security model:
//   1. Reject unauthenticated requests (no Bearer token -> 401).
//   2. Verify the Bearer token against supabase.auth.getUser(). The token is
//      the user's own access token (anon key is NOT used for identification).
//   3. Use the authenticated user's id (server-verified) for all deletions.
//      Never trust an id supplied by the client body.
//   4. Rely on ON DELETE CASCADE from auth.users(id) to remove profiles and
//      all dependent rows referenced with `REFERENCES auth.users(id)
//      ON DELETE CASCADE`.
//
// Invocation (from the iOS client):
//   supabase.functions.invoke("delete-account", options: FunctionInvokeOptions())
//   The SDK attaches the current session's Bearer token automatically.
// ===========================================================================

// deno-lint-ignore-file no-explicit-any
import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL");
const SUPABASE_ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY");
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function jsonResponse(body: unknown, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    return jsonResponse({ error: "method_not_allowed" }, 405);
  }

  if (!SUPABASE_URL || !SUPABASE_ANON_KEY || !SUPABASE_SERVICE_ROLE_KEY) {
    // Missing server configuration - fail closed.
    return jsonResponse({ error: "server_misconfigured" }, 500);
  }

  // ---- 1. Authenticate the caller ----
  const authHeader = req.headers.get("Authorization") ?? "";
  if (!authHeader.toLowerCase().startsWith("bearer ")) {
    return jsonResponse({ error: "unauthenticated" }, 401);
  }

  // Use the anon key client together with the caller's JWT to resolve identity.
  const userClient = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: userData, error: userError } = await userClient.auth.getUser();
  if (userError || !userData?.user) {
    return jsonResponse({ error: "invalid_token" }, 401);
  }
  const userId = userData.user.id;

  // ---- 2. Delete the auth.users row with service_role ----
  //        ON DELETE CASCADE on public.profiles(id), public.posts(user_id),
  //        public.likes(user_id), public.comments(user_id), public.follows
  //        (both FK columns) will remove all directly-owned rows.
  const adminClient = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { error: deleteError } = await adminClient.auth.admin.deleteUser(
    userId,
  );
  if (deleteError) {
    // Do NOT leak the raw admin error to the client.
    console.error("admin.deleteUser failed", {
      user_id: userId,
      message: deleteError.message,
    });
    return jsonResponse({ error: "deletion_failed" }, 500);
  }

  return jsonResponse({ ok: true }, 200);
});
