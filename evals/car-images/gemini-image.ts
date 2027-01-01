// One picture from Gemini, and what it cost.
import { readFileSync } from "node:fs";
const GEMINI = "gemini-nano-banana-3", GEMINI_SIZE = "2K";
const GEMINI_PRICE = { in: 1.5, text: 7.5, image: 30 }; // dollars per million tokens, 2026-12-31

export async function gemini(parts: ({ text: string } | { image: string })[], size: string, thinking?: string) {
  const input = parts.map((p) => "text" in p ? { type: "text", text: p.text } : { type: "image", mime_type: p.image.endsWith(".png") ? "image/png" : "image/jpeg", data: readFileSync(p.image).toString("base64") });
  const res = await fetch("https://generativelanguage.googleapis.com/v1beta/interactions", {
    method: "POST", signal: AbortSignal.timeout(280_000),
    headers: { "x-goog-api-key": process.env.GEMINI_API_KEY!, "Content-Type": "application/json", "Api-Revision": "2026-05-20" },
    body: JSON.stringify({
      model: GEMINI, store: false, input, ...(thinking ? { generation_config: { thinking_level: thinking } } : {}),
      response_format: { type: "image", background: "transparent", mime_type: "image/png", image_size: GEMINI_SIZE, aspect_ratio: size === "1024x1024" ? "1:1" : "16:9" },
    }),
  });
  const reply: any = await res.json();
  if (!res.ok) throw new Error(`Gemini ${res.status}: ${reply.error?.message ?? ""}`.slice(0, 400));
  const image = (reply.steps ?? []).filter((s: any) => s.type === "model_output").flatMap((s: any) => s.content ?? []).find((c: any) => c.type === "image");
  if (!image) throw new Error("Gemini: no picture in the reply: " + JSON.stringify(reply).slice(0, 400));
  return { png: new Uint8Array(Buffer.from(image.data, "base64")), usage: reply.usage };
}
/// Uses the size we asked for (2K, 1,680 tokens) as the picture's own cost, and the reply's counts for the rest.
export function geminiDollars(u: any) {
  const input = u?.total_input_tokens ?? 0, out = u?.total_output_tokens ?? 1680, thought = u?.total_thought_tokens ?? 0;
  return (input * GEMINI_PRICE.in + Math.max(0, out - 1680) * GEMINI_PRICE.text + 1680 * GEMINI_PRICE.image + thought * GEMINI_PRICE.text) / 1e6;
}
