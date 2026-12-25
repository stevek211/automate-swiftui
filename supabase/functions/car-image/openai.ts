// The only file that talks to OpenAI. Secret: OPENAI_API_KEY.
// Models and prices checked 2026-12-25: https://developers.openai.com/api/docs/pricing
export const IMAGE_MODEL = Deno.env.get("CAR_IMAGE_MODEL") ?? "gpt-image-2.6-sunburst";
const IMAGE_QUALITY = Deno.env.get("CAR_IMAGE_QUALITY") ?? "high";
const IMAGE_SIZE = "1536x768"; // same 2:1 shape as the finished picture, and a third cheaper than 1536x1024
const TEXT_MODEL = Deno.env.get("CAR_TEXT_MODEL") ?? "gpt-6-luna";
/// Dollars per million tokens. Update these if you change the models.
const PRICE = { promptIn: 5, photoIn: 8, imageOut: 30, textIn: 0.10, textOut: 0.50 };

/// Set aside before each step, then corrected to the real cost.
export const RESERVE = { image: 0.07, lookup: 0.002 };

export const hasKey = () => !!Deno.env.get("OPENAI_API_KEY");

export class OpenAIError extends Error {
  /// free: OpenAI refused before doing any work, so nothing was charged.
  constructor(message: string, readonly free: boolean) { super(message); }
}

async function post(path: string, body: FormData | object, timeoutMs: number) {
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
    throw new OpenAIError(`${path}: ${e instanceof Error ? e.message : e}`, false); // may still be charged
  }
  const detail = await res.json().catch(() => null);
  // 400 means this request will never work, so it counts as a try. The rest (bad key, no credit, busy) may clear up.
  throw new OpenAIError(`${path}: ${res.status} ${detail?.error?.code ?? ""} ${detail?.error?.message ?? ""}`.slice(0, 300), res.status !== 400);
}

/// With photos (JPEG), the model copies the car in them. That costs one to three cents more and takes about as long.
export async function makeImage(prompt: string, photos: Blob[] = []): Promise<{ png: Uint8Array; dollars: number }> {
  const options = { model: IMAGE_MODEL, prompt, size: IMAGE_SIZE, quality: IMAGE_QUALITY, background: "transparent", output_format: "png", n: 1 };
  let body: FormData | object = options;
  if (photos.length) {
    const form = body = new FormData();
    for (const [k, v] of Object.entries(options)) form.append(k, String(v));
    photos.forEach((p, i) => form.append("image[]", new Blob([p], { type: "image/jpeg" }), `reference-${i + 1}.jpg`));
  }
  const reply = await post(photos.length ? "images/edits" : "images/generations", body, 125_000);
  const b64 = reply.data?.[0]?.b64_json;
  if (!b64) throw new OpenAIError("no picture in the reply", false);
  const u = reply.usage, photoTokens = u?.input_tokens_details?.image_tokens ?? 0;
  return {
    png: Uint8Array.from(atob(b64), (c) => c.charCodeAt(0)),
    dollars: u ? ((u.input_tokens - photoTokens) * PRICE.promptIn + photoTokens * PRICE.photoIn + u.output_tokens * PRICE.imageOut) / 1e6 : RESERVE.image,
  };
}

/// Asks the text model a question it must answer in the given shape, optionally about a picture.
export async function ask<T>(
  q: { name: string; schema: unknown; instructions?: string; text: string; png?: Uint8Array }, timeoutMs = 25_000,
): Promise<{ answer: T; dollars: number }> {
  const content: unknown[] = [{ type: "input_text", text: q.text }];
  if (q.png) {
    let binary = "";
    for (let i = 0; i < q.png.length; i += 0x8000) binary += String.fromCharCode(...q.png.subarray(i, i + 0x8000));
    content.push({ type: "input_image", image_url: `data:image/png;base64,${btoa(binary)}`, detail: "high" });
  }
  const reply = await post("responses", {
    model: TEXT_MODEL, instructions: q.instructions, input: [{ role: "user", content }], max_output_tokens: 3000, store: false,
    text: { format: { type: "json_schema", name: q.name, schema: q.schema, strict: true } },
  }, timeoutMs);
  const u = reply.usage;
  const dollars = u ? (u.input_tokens * PRICE.textIn + u.output_tokens * PRICE.textOut) / 1e6 : 0;
  const text = (reply.output ?? []).flatMap((o: { content?: { type: string; text?: string }[] }) => o.content ?? [])
    .find((c: { type: string }) => c.type === "output_text")?.text;
  if (!text) throw new OpenAIError("no answer in the reply", false);
  return { answer: JSON.parse(text) as T, dollars };
}
