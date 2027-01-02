// deno test --allow-env --allow-read --allow-net --node-modules-dir=none supabase/functions/sentry-fix/test.ts
import { assert, assertEquals } from "jsr:@std/assert@1";
import { PGlite } from "npm:@electric-sql/pglite@0.3";

const SECRET = "shh";
async function sign(body: string) {
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(SECRET), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return [...new Uint8Array(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(body)))].map((b) => b.toString(16).padStart(2, "0")).join("");
}

Deno.test({ name: "sentry-fix", sanitizeOps: false, sanitizeResources: false, fn: async (t) => {
  const db = await PGlite.create();
  await db.exec("create role anon; create role authenticated; create role service_role;");
  await db.exec(await Deno.readTextFile(new URL("../../migrations/20270102090000_alert_fixes.sql", import.meta.url)));

  // Stand-ins for the database's web address and for Claude.
  const fired: { text: string }[] = []; let routineAnswers = 200;
  const server = Deno.serve({ port: 0, hostname: "127.0.0.1", onListen() {} }, async (req) => {
    const url = new URL(req.url);
    if (url.pathname === "/fire") {
      assertEquals(req.headers.get("Authorization"), "Bearer routine-token");
      fired.push(await req.json());
      return Response.json({ claude_code_session_url: "https://claude.ai/code/session_1" }, { status: routineAnswers });
    }
    if (url.pathname.endsWith("/rpc/alert_fix_claim")) {
      return Response.json((await db.query<{ r: string }>("select public.alert_fix_claim($1) r", [(await req.json()).p_issue])).rows[0].r);
    }
    const id = url.searchParams.get("issue_id")!.replace("eq.", "");
    if (req.method === "DELETE") await db.query("delete from alert_fixes where issue_id = $1", [id]);
    else await db.query("update alert_fixes set session_url = $2 where issue_id = $1", [id, (await req.json()).session_url]);
    return new Response(null, { status: 204 });
  });
  const base = `http://127.0.0.1:${server.addr.port}`;
  for (const [k, v] of Object.entries({ SUPABASE_URL: base, SUPABASE_SERVICE_ROLE_KEY: "service", SENTRY_CLIENT_SECRET: SECRET,
    CLAUDE_ROUTINE_URL: `${base}/fire`, CLAUDE_ROUTINE_TOKEN: "routine-token" })) Deno.env.set(k, v);
  Deno.env.delete("SENTRY_DSN");

  let handler!: (req: Request) => Promise<Response>;
  const serve = Deno.serve;
  (Deno as { serve: unknown }).serve = (h: typeof handler) => { handler = h; };
  await import("./index.ts");
  (Deno as { serve: unknown }).serve = serve;

  const alert = (id: string, more: object = {}) => ({ data: { event: { issue_id: id, title: "Receipt failed for a@b.com", tags: [["environment", "production"], ["feature", "receipts"]],
    exception: { values: [{ type: "URLError", value: "timed out", stacktrace: { frames: [{ function: "read", filename: "ReceiptService.swift", lineno: 12, in_app: true }] } }] }, ...more } } });
  const call = async (payload: unknown, { signature, resource = "event_alert" }: { signature?: string; resource?: string } = {}) => {
    const body = JSON.stringify(payload);
    const res = await handler(new Request("http://x/sentry-fix", { method: "POST", body,
      headers: { "Sentry-Hook-Signature": signature ?? await sign(body), "Sentry-Hook-Resource": resource } }));
    return [res.status, await res.json()];
  };

  await t.step("things that are only good to know start nothing", async () => {
    assertEquals(await call(alert("info-1", { level: "info" })), [200, { skipped: "only for your information" }]);
    assertEquals(fired.length, 0);
  });

  await t.step("only Sentry is believed", async () => {
    assertEquals((await call(alert("1"), { signature: "0".repeat(64) }))[0], 401);
    assertEquals((await call(alert("1"), { signature: "nonsense" }))[0], 401);
    Deno.env.delete("SENTRY_CLIENT_SECRET");
    assertEquals((await call(alert("1")))[0], 401);
    Deno.env.set("SENTRY_CLIENT_SECRET", SECRET);
    assertEquals(fired.length, 0);
  });
  await t.step("one problem starts one session", async () => {
    assertEquals(await call(alert("1")), [200, { started: "https://claude.ai/code/session_1" }]);
    assertEquals(await call(alert("1")), [200, { skipped: "already_asked" }]);
    assertEquals(fired.length, 1);
    assert(fired[0].text.includes("* read (ReceiptService.swift:12)") && fired[0].text.includes("Feature: receipts"));
    assert(!fired[0].text.includes("a@b.com"));
    assertEquals((await db.query("select session_url from alert_fixes")).rows, [{ session_url: "https://claude.ai/code/session_1" }]);
  });
  await t.step("development, our own problems and other messages are skipped", async () => {
    assertEquals((await call(alert("2", { tags: [["environment", "development"]] })))[1], { skipped: "not production" });
    assertEquals((await call(alert("2", { tags: [["environment", "production"], ["feature", "auto-fix"]] })))[1], { skipped: "our own problem" });
    assertEquals((await call(alert("2"), { resource: "installation" }))[1], { skipped: "not an alert" });
    assertEquals(fired.length, 1);
  });
  await t.step("a failed start can be tried again", async () => {
    routineAnswers = 503;
    assertEquals((await call(alert("3")))[0], 500);
    routineAnswers = 200;
    assertEquals((await call(alert("3")))[0], 200);
  });
  await t.step("five a day at most, and again after three days", async () => {
    for (const id of ["4", "5", "6"]) await call(alert(id));
    assertEquals((await call(alert("7")))[1], { skipped: "daily_limit" });
    await db.exec("update alert_fixes set asked_at = now() - interval '4 days'");
    assertEquals((await call(alert("1")))[1], { started: "https://claude.ai/code/session_1" });
  });
  await t.step("the app's own keys can't reach any of it", async () => {
    for (const role of ["anon", "authenticated"]) {
      await db.exec(`set role ${role}`);
      for (const sql of ["select * from public.alert_fixes", "select public.alert_fix_claim('9')"]) {
        const refused = await db.query(sql).then(() => false, () => true);
        assert(refused, `${role}: ${sql}`);
      }
      await db.exec("reset role");
    }
  });
  await server.shutdown();
} });
