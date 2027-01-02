// Permanently deletes the calling user: their files, their rows in every table, then
// their login. Called from Settings → Account → Delete account.
//
// Only ever acts on the user the session belongs to; the request body is ignored.
// The login goes last, so if anything fails the person can still sign in and try again.
import { adminClient, checkUser, json } from "../_shared/auth.ts";
import { problem } from "../_shared/report.ts";

// Every table with rows about a person, and the column that says whose they are.
// Children come before `vehicles`. A table this database doesn't have yet is skipped.
const USER_TABLES: [table: string, column: string][] = [
  ["vehicle_documents", "user_id"],
  ["vehicle_oem_schedules", "user_id"],
  ["cached_recommendations", "user_id"],
  ["maintenance_items", "user_id"],
  ["service_logs", "user_id"],
  ["vehicles", "user_id"],
  ["profiles", "id"],
];
// Storage buckets with a "<user id>/<file>" folder per person.
const USER_BUCKETS = ["vehicle-documents"];
const PAGE = 100;

const isMissingTable = (error: { code?: string }) => error.code === "PGRST205" || error.code === "42P01";
const isMissingBucket = (error: { message?: string }) => /bucket not found/i.test(error.message ?? "");

type Admin = ReturnType<typeof adminClient>;

async function deleteFiles(admin: Admin, bucket: string, userId: string) {
  while (true) {
    // Always the first page: the previous one is gone by now.
    const { data: files, error } = await admin.storage.from(bucket).list(userId, { limit: PAGE });
    if (error) {
      if (isMissingBucket(error)) return;
      throw new Error(`listing ${bucket}: ${error.message}`);
    }
    if (!files?.length) return;
    const { data: removed, error: removeError } = await admin.storage.from(bucket)
      .remove(files.map((f) => `${userId}/${f.name}`));
    if (removeError) throw new Error(`emptying ${bucket}: ${removeError.message}`);
    if (!removed?.length) throw new Error(`emptying ${bucket}: nothing was removed`); // don't loop forever
  }
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "method not allowed" }, 405);

  try {
    const { user, alreadyDeleted } = await checkUser(req);
    // The app is trying again because it never heard back the first time.
    if (alreadyDeleted) return json({ deleted: true });
    if (!user) return json({ error: "unauthorized" }, 401);
    const admin = adminClient();

    for (const bucket of USER_BUCKETS) await deleteFiles(admin, bucket, user.id);

    // Hard delete, including rows the app had only marked as deleted.
    for (const [table, column] of USER_TABLES) {
      const { error } = await admin.from(table).delete().eq(column, user.id);
      if (error && !isMissingTable(error)) throw new Error(`deleting from ${table}: ${error.message}`);
    }

    // Car lookups are shared by everyone, so keep the lookup but forget who asked.
    const { error: requestError } = await admin.from("schedule_requests")
      .update({ requested_by: null }).eq("requested_by", user.id);
    if (requestError && !isMissingTable(requestError)) throw new Error(`clearing schedule_requests: ${requestError.message}`);

    const { error } = await admin.auth.admin.deleteUser(user.id);
    if (error) throw new Error(`deleting the login: ${error.message}`);
    return json({ deleted: true });
  } catch (e) {
    console.error("delete-account failed:", e);
    problem("account", "Deleting an account failed", { error: e });
    return json({ error: "could not delete account" }, 500);
  }
});
