// Proxies the app's Perplexity chat-completion calls so the API key stays on the server.
// The app sends the same JSON body it used to send to Perplexity; the reply (an SSE stream)
// is passed straight through.
//
// Secret: PERPLEXITY_API_KEY  (supabase secrets set PERPLEXITY_API_KEY=...)
import { json, requireUser } from "../_shared/auth.ts";

const ENDPOINT = "https://api.perplexity.ai/chat/completions";
// Only the models the app uses, so a stolen session can't run up a bill on pricier ones.
const ALLOWED_MODELS = new Set(["sonar", "sonar-pro"]);
const MAX_TOKENS_CAP = 16_000; // GUESS: generous ceiling; the app's largest call is the OEM schedule.

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "method not allowed" }, 405);

  const user = await requireUser(req);
  if (!user) return json({ error: "unauthorized" }, 401);

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return json({ error: "invalid JSON" }, 400);
  }
  if (typeof body.model !== "string" || !ALLOWED_MODELS.has(body.model)) {
    return json({ error: "model not allowed" }, 400);
  }
  if (typeof body.max_tokens === "number" && body.max_tokens > MAX_TOKENS_CAP) {
    body.max_tokens = MAX_TOKENS_CAP;
  }

  const upstream = await fetch(ENDPOINT, {
    method: "POST",
    headers: {
      "Authorization": `Bearer ${Deno.env.get("PERPLEXITY_API_KEY")}`,
      "Content-Type": "application/json",
      "Accept": req.headers.get("Accept") ?? "application/json",
    },
    body: JSON.stringify(body),
  });

  return new Response(upstream.body, {
    status: upstream.status,
    headers: {
      "Content-Type": upstream.headers.get("Content-Type") ?? "application/json",
      "Cache-Control": "no-cache",
    },
  });
});
