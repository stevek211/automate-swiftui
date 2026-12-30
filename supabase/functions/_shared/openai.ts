// Calls to OpenAI, shared by the functions that use it. Secret: OPENAI_API_KEY.
export const hasKey = () => !!Deno.env.get("OPENAI_API_KEY");

export class OpenAIError extends Error {
  /// free: OpenAI refused before doing any work, so nothing was charged.
  /// kind: what went wrong with nothing from the request in it, so it is always safe to log.
  constructor(message: string, readonly free: boolean, readonly kind = "failed", readonly dollars = 0) { super(message); }
}

export async function post(path: string, body: FormData | object, timeoutMs: number) {
  const form = body instanceof FormData;
  let res: Response;
  try {
    res = await fetch(`https://api.openai.com/v1/${path}`, {
      method: "POST",
      headers: { "Authorization": `Bearer ${Deno.env.get("OPENAI_API_KEY")}`, ...(form ? {} : { "Content-Type": "application/json" }) },
      body: form ? body : JSON.stringify(body),
      signal: AbortSignal.timeout(timeoutMs),
    });
    if (res.ok) return await res.json();
  } catch (e) {
    throw new OpenAIError(`${path}: ${e instanceof Error ? e.message : e}`, false, "no answer"); // may still be charged
  }
  const detail = await res.json().catch(() => null);
  // 400 means this request will never work, so it counts as a try. The rest (bad key, no credit, busy) may clear up.
  throw new OpenAIError(`${path}: ${res.status} ${detail?.error?.code ?? ""} ${detail?.error?.message ?? ""}`.slice(0, 300), res.status !== 400, `answered ${res.status}`);
}

export interface Question {
  model: string;
  /// Dollars per million tokens.
  price: { in: number; out: number };
  name: string;
  schema: unknown;
  instructions?: string;
  text: string;
  pictures?: { type: "image/png" | "image/jpeg"; bytes: Uint8Array }[];
  detail?: "high" | "original";
  effort?: "low";
  maxTokens?: number;
}

function base64(bytes: Uint8Array): string {
  let binary = "";
  for (let i = 0; i < bytes.length; i += 0x8000) binary += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return btoa(binary);
}

/// Asks a model a question it must answer in the given shape, optionally about pictures.
export async function ask<T>(q: Question, timeoutMs = 25_000): Promise<{ answer: T; dollars: number }> {
  const reply = await post("responses", {
    model: q.model, instructions: q.instructions, max_output_tokens: q.maxTokens ?? 3000, store: false,
    input: [{ role: "user", content: [
      { type: "input_text", text: q.text },
      ...(q.pictures ?? []).map((p) => ({ type: "input_image", image_url: `data:${p.type};base64,${base64(p.bytes)}`, detail: q.detail ?? "high" })),
    ] }],
    ...(q.effort ? { reasoning: { effort: q.effort } } : {}),
    text: { format: { type: "json_schema", name: q.name, schema: q.schema, strict: true } },
  }, timeoutMs);
  const u = reply.usage;
  const dollars = u ? (u.input_tokens * q.price.in + u.output_tokens * q.price.out) / 1e6 : 0;
  const text = (reply.output ?? []).flatMap((o: { content?: { type: string; text?: string }[] }) => o.content ?? [])
    .find((c: { type: string }) => c.type === "output_text")?.text;
  if (!text) throw new OpenAIError("no answer in the reply", false, "no answer in the reply", dollars);
  try {
    return { answer: JSON.parse(text) as T, dollars };
  } catch { // cut off at max_output_tokens. The parser's own message would quote the answer.
    throw new OpenAIError("the answer was cut off", false, "the answer was cut off", dollars);
  }
}
