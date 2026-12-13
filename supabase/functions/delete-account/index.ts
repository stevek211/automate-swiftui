// Permanently deletes the calling user: their rows in every user-owned table, then
// their auth user. Called from Settings → Account → Delete account.
//
// Uses the service-role key, which Supabase injects into Edge Functions automatically.
import { createClient } from "jsr:@supabase/supabase-js@2";
import { json, requireUser, SUPABASE_URL } from "../_shared/auth.ts";

// Every table that holds rows keyed by user_id. Add new tables here as data moves to
// the server (service logs, documents, maintenance items…).
const USER_TABLES = ["vehicles"];
// Storage buckets with a "<user_id>/..." folder per user. None yet.
const USER_BUCKETS: string[] = [];

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "method not allowed" }, 405);

  const user = await requireUser(req);
  if (!user) return json({ error: "unauthorized" }, 401);

  const admin = createClient(SUPABASE_URL, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false },
  });

  for (const table of USER_TABLES) {
    // Hard delete, including rows the app had soft-deleted (deleted_at set).
    const { error } = await admin.from(table).delete().eq("user_id", user.id);
    if (error) {
      console.error(`delete from ${table} failed`, error);
      return json({ error: `could not delete ${table}` }, 500);
    }
  }

  for (const bucket of USER_BUCKETS) {
    const { data: files } = await admin.storage.from(bucket).list(user.id, { limit: 1000 });
    if (files?.length) {
      await admin.storage.from(bucket).remove(files.map((f) => `${user.id}/${f.name}`));
    }
  }

  const { error } = await admin.auth.admin.deleteUser(user.id);
  if (error) {
    console.error("deleteUser failed", error);
    return json({ error: "could not delete user" }, 500);
  }
  return json({ deleted: true });
});
