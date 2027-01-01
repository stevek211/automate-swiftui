// The models that make and check car pictures. The calls themselves are in ../_shared/openai.ts.
// Models and prices checked 2026-12-25: https://developers.openai.com/api/docs/pricing
import { ask as askModel, OpenAIError, post } from "../_shared/openai.ts";
export { hasKey, OpenAIError } from "../_shared/openai.ts";

export const IMAGE_MODEL = Deno.env.get("CAR_IMAGE_MODEL") ?? "gpt-image-2.6-sunburst";
const IMAGE_QUALITY = Deno.env.get("CAR_IMAGE_QUALITY") ?? "high";
const TEXT_MODEL = Deno.env.get("CAR_TEXT_MODEL") ?? "gpt-6-luna";
/// Dollars per million tokens. Update these if you change the models.
const PRICE = { promptIn: 5, photoIn: 8, imageOut: 30, textIn: 0.10, textOut: 0.50 };

/// Set aside before each step, then corrected to the real cost.
export const RESERVE = { image: 0.16, lookup: 0.002 };
/// Counted for a picture that may have been charged for, when we never heard back.
export const LOST_IMAGE = 0.10;

/// With photos (JPEG), the model copies the car in them. That costs one to three cents more and takes about as long.
export async function makeImage(prompt: string, size: string, photos: Blob[] = [], timeoutMs = 125_000): Promise<{ png: Uint8Array; dollars: number }> {
  const options = { model: IMAGE_MODEL, prompt, size, quality: IMAGE_QUALITY, background: "transparent", output_format: "png", n: 1 };
  let body: FormData | object = options;
  if (photos.length) {
    const form = body = new FormData();
    for (const [k, v] of Object.entries(options)) form.append(k, String(v));
    photos.forEach((p, i) => form.append("image[]", new Blob([p], { type: "image/jpeg" }), `reference-${i + 1}.jpg`));
  }
  const reply = await post(photos.length ? "images/edits" : "images/generations", body, timeoutMs);
  const b64 = reply.data?.[0]?.b64_json;
  if (!b64) throw new OpenAIError("no picture in the reply", false);
  const u = reply.usage, photoTokens = u?.input_tokens_details?.image_tokens ?? 0;
  return {
    png: Uint8Array.from(atob(b64), (c) => c.charCodeAt(0)),
    dollars: u ? ((u.input_tokens - photoTokens) * PRICE.promptIn + photoTokens * PRICE.photoIn + u.output_tokens * PRICE.imageOut) / 1e6 : LOST_IMAGE,
  };
}

/// Asks the text model a question it must answer in the given shape, optionally about a picture.
export function ask<T>(
  q: { name: string; schema: unknown; instructions?: string; text: string; png?: Uint8Array }, timeoutMs?: number,
): Promise<{ answer: T; dollars: number }> {
  const { png, ...question } = q;
  return askModel<T>({
    ...question, model: TEXT_MODEL, price: { in: PRICE.textIn, out: PRICE.textOut },
    pictures: png ? [{ type: "image/png", bytes: png }] : [],
  }, timeoutMs);
}
