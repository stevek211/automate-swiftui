// Shared helpers for the app's Edge Functions.
import { createClient, type User } from "jsr:@supabase/supabase-js@2";

export const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;

/// Supabase gives functions its new keys as a JSON dictionary, and the older ones by name.
function projectKey(dictionary: string, legacy: string): string {
  const keys = Deno.env.get(dictionary);
  const key = (keys && JSON.parse(keys)["default"]) || Deno.env.get(legacy);
  if (!key) throw new Error(`${dictionary} and ${legacy} are both missing`);
  return key;
}

/// Can read and delete anyone's data. Only use it with an id that came from `requireUser`.
export function adminClient() {
  return createClient(SUPABASE_URL, projectKey("SUPABASE_SECRET_KEYS", "SUPABASE_SERVICE_ROLE_KEY"), {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

/// Returns the signed-in user for the request's bearer token, or null.
/// Asks the auth server, so a deleted user's leftover token is refused.
export async function requireUser(req: Request): Promise<User | null> {
  return (await checkUser(req)).user;
}

/// As above, and says when the session is genuine but its user has already been deleted.
export async function checkUser(req: Request): Promise<{ user: User | null; alreadyDeleted: boolean }> {
  const token = req.headers.get("Authorization")?.replace(/^Bearer\s+/i, "");
  if (!token) return { user: null, alreadyDeleted: false };
  const supabase = createClient(SUPABASE_URL, projectKey("SUPABASE_PUBLISHABLE_KEYS", "SUPABASE_ANON_KEY"), {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data, error } = await supabase.auth.getUser(token);
  if (error || !data.user) return { user: null, alreadyDeleted: error?.code === "user_not_found" };
  return { user: data.user, alreadyDeleted: false };
}
