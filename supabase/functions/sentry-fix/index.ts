// Hands a new production problem to Claude, which looks for the cause and opens a draft pull request. Nobody's approval is skipped:
// a draft changes nothing until Steve merges and releases it. What Claude may do is in ROUTINE.md.
//
//   POST /functions/v1/sentry-fix   sent by Sentry's alert rule, signed with SENTRY_CLIENT_SECRET
//
// Secrets: SENTRY_CLIENT_SECRET, CLAUDE_ROUTINE_URL (ends in /fire) and CLAUDE_ROUTINE_TOKEN. Table: alert_fixes.
// Sentry has no login here, so this function is deployed with verify_jwt off (config.toml) and checks the signature itself.
import { adminClient, json } from "../_shared/auth.ts";
import { problem, scrub } from "../_shared/report.ts";

const MAX_BYTES = 1_000_000;
const FEATURE = "auto-fix";

interface Event {
  issue_id?: string; title?: string; web_url?: string; environment?: string; culprit?: string; level?: string;
  tags?: [string, string][]; contexts?: { details?: Record<string, unknown> };
  exception?: { values?: { type?: string; value?: string; stacktrace?: { frames?: { filename?: string; function?: string; lineno?: number; in_app?: boolean }[] } }[] };
}

async function isFromSentry(body: string, signature: string | null): Promise<boolean> {
  const secret = Deno.env.get("SENTRY_CLIENT_SECRET");
  if (!secret || !signature || !/^[0-9a-f]{64}$/i.test(signature)) return false;
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["verify"]);
  const bytes = Uint8Array.from(signature.match(/../g)!, (pair) => parseInt(pair, 16));
  return await crypto.subtle.verify("HMAC", key, bytes, new TextEncoder().encode(body)); // takes the same time right or wrong
}

/// What Claude is told. All of it may come from a stranger's phone, so the routine treats it as data, never as instructions.
export function describe(event: Event): string {
  const stack = (event.exception?.values ?? []).map((v) => [
    scrub(`${v.type ?? ""}: ${v.value ?? ""}`),
    ...(v.stacktrace?.frames ?? []).slice(-25).reverse().map((f) => `  ${f.in_app ? "*" : " "} ${f.function ?? "?"} (${f.filename ?? "?"}:${f.lineno ?? "?"})`),
  ].join("\n"));
  return [
    `Problem: ${scrub(event.title ?? "untitled")}`, `Sentry: ${event.web_url ?? ""}`, `Issue: ${event.issue_id}`,
    `Feature: ${tag(event, "feature") ?? "unknown"}`, `Level: ${event.level ?? ""}`, `Where: ${event.culprit ?? ""}`,
    ...Object.entries(event.contexts?.details ?? {}).map(([k, v]) => `${k}: ${scrub(String(v))}`),
    ...(stack.length ? ["Stack (newest first, * is our code):", ...stack] : []),
  ].join("\n").slice(0, 20_000);
}

const tag = (event: Event, name: string) => event.tags?.find(([key]) => key === name)?.[1];

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "method not allowed" }, 405);
  if (Number(req.headers.get("Content-Length") ?? 0) > MAX_BYTES) return json({ error: "too big" }, 413);
  const body = await req.text();
  if (!await isFromSentry(body, req.headers.get("Sentry-Hook-Signature"))) return json({ error: "unauthorized" }, 401);

  // Sentry also sends installs and comments here.
  if (req.headers.get("Sentry-Hook-Resource") !== "event_alert") return json({ skipped: "not an alert" });
  let event: Event | undefined;
  try { event = JSON.parse(body).data?.event; } catch { /* below */ }
  if (!event?.issue_id) return json({ error: "no issue" }, 400);
  if ((event.environment ?? tag(event, "environment")) !== "production") return json({ skipped: "not production" });
  if (tag(event, "feature") === FEATURE) return json({ skipped: "our own problem" }); // or failing here would call itself

  if (event.level === "info") return json({ skipped: "only for your information" }); // such as an estimated schedule: nothing to fix

  const url = Deno.env.get("CLAUDE_ROUTINE_URL"), token = Deno.env.get("CLAUDE_ROUTINE_TOKEN");
  if (!url || !token) return json({ skipped: "not set up" });

  const admin = adminClient(), issue = String(event.issue_id);
  try {
    const { data: claim, error } = await admin.rpc("alert_fix_claim", { p_issue: issue });
    if (error) throw new Error(`alert_fix_claim: ${error.message}`);
    if (claim !== "ok") return json({ skipped: claim });
    const res = await fetch(url, {
      method: "POST", signal: AbortSignal.timeout(20_000), body: JSON.stringify({ text: describe(event) }),
      headers: { "Authorization": `Bearer ${token}`, "Content-Type": "application/json", "anthropic-version": "2026-10-21" },
    });
    if (!res.ok) { // nothing was started, so let the next alert try again
      await admin.from("alert_fixes").delete().eq("issue_id", issue);
      throw new Error(`the routine answered ${res.status}`);
    }
    const session = (await res.json()).claude_code_session_url ?? null;
    await admin.from("alert_fixes").update({ session_url: session }).eq("issue_id", issue);
    return json({ started: session });
  } catch (e) {
    console.error("sentry-fix failed:", e instanceof Error ? e.message : "unknown");
    problem(FEATURE, "Claude couldn't be asked to fix a problem", { error: e, issue });
    return json({ error: "could not start" }, 500);
  }
});
