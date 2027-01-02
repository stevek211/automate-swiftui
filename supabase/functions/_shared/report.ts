// Sends problems to Sentry, which emails Steve. Does nothing without the secret SENTRY_DSN, and never makes a request fail.
// Sentry emails once per problem: when it's new, when it comes back after being resolved, or when it spikes.
// It posts straight to Sentry: their package would add native compilers to every function, and only one small message is needed.

declare const EdgeRuntime: { waitUntil(work: Promise<unknown>): void } | undefined;

const PROD = "nlugowdxamlfrfyfygjd";

/// A DSN is https://<key>@<host>/<project>.
async function send(event: Record<string, unknown>) {
  const dsn = new URL(Deno.env.get("SENTRY_DSN")!);
  const id = crypto.randomUUID().replaceAll("-", "");
  const body = [{ event_id: id, sent_at: new Date().toISOString() }, { type: "event" }, { ...event, event_id: id }].map((line) => JSON.stringify(line)).join("\n");
  const res = await fetch(`${dsn.origin}/api${dsn.pathname}/envelope/`, {
    method: "POST", body, signal: AbortSignal.timeout(3000),
    headers: { "Content-Type": "application/x-sentry-envelope", "X-Sentry-Auth": `Sentry sentry_version=7, sentry_key=${dsn.username}, sentry_client=reevvv/1` },
  });
  await res.body?.cancel();
  if (!res.ok) throw new Error(`Sentry answered ${res.status}`);
}

/// Takes out anything that could say who someone is or open an account, in case an error repeats it.
export function scrub(text: string): string {
  return text
    .replace(/[\w.+-]+@[\w-]+\.[\w.-]+/g, "[email]")
    .replace(/\beyJ[\w-]+\.[\w-]+\.[\w-]*/g, "[token]")
    .replace(/\b(Bearer\s+|sk-|sb_secret_|AIza)[\w.-]+/gi, "[key]")
    .replace(/\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b/gi, "[id]")
    .replace(/\b(?=[A-HJ-NPR-Z]*\d)(?=\d*[A-HJ-NPR-Z])[A-HJ-NPR-Z0-9]{17}\b/gi, "[VIN]")
    .replace(/(https?:\/\/[^\s?"']+)\?[^\s"']*/g, "$1")
    .slice(0, 500);
}

const KNOWN = ["Error", "TypeError", "RangeError", "SyntaxError", "TimeoutError", "AbortError", "OpenAIError"];

interface Details {
  /// Never pass one from receipt-read: it could quote the receipt.
  error?: unknown;
  level?: "error" | "warning";
  /// A new alert each day, for limits that reset overnight.
  daily?: boolean;
  [detail: string]: unknown;
}

/// `name` says what went wrong and groups the alert, so keep cars and numbers in the details.
export function problem(feature: string, name: string, { error, level = "error", daily = false, ...details }: Details = {}) {
  try {
    if (!Deno.env.get("SENTRY_DSN")) return;
    const extra: Record<string, string> = {};
    for (const [key, value] of Object.entries(details)) extra[key] = scrub(String(value));
    if (error !== undefined) {
      extra.error = scrub(error instanceof Error ? error.message : String(error));
      if (error instanceof Error && KNOWN.includes(error.name)) extra.type = error.name;
      if (error instanceof Error && error.stack) extra.stack = error.stack.split("\n").filter((l) => /^\s+at /.test(l)).slice(0, 12).map(scrub).join("\n");
    }
    const sent = send({
      message: name, level, platform: "javascript", timestamp: Date.now() / 1000, server_name: "edge-functions",
      environment: Deno.env.get("SUPABASE_URL")?.includes(PROD) ? "production" : "development", tags: { feature }, contexts: { details: extra },
      fingerprint: [feature, name, ...(daily ? [new Date().toISOString().slice(0, 10)] : [])],
    }).catch((e) => console.error("alert not sent:", e instanceof Error ? e.message : "unknown"));
    // Sent after the reply, so nobody waits for it.
    if (typeof EdgeRuntime !== "undefined") EdgeRuntime.waitUntil(sent);
  } catch (e) {
    console.error("alert not sent:", e instanceof Error ? e.message : "unknown");
  }
}
