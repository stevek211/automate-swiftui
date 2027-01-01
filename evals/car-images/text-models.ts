// One question to a Gemini text model, answered in a set shape, optionally about pictures.
import { readFileSync } from "node:fs";
/// Dollars per million tokens, from ai.google.dev/gemini-api/docs/pricing on 2026-12-31.
export const PRICES: Record<string, [number, number]> = { "gemini-helium": [1.5, 7.5], "gemini-4-carbon": [4, 20] };
export async function ask(model: string, text: string, schema: unknown, pictures: string[] = [], thinking?: "low"): Promise<{ answer: any; dollars: number }> {
  const parts = [{ text }, ...pictures.map((p) => ({ inlineData: { mimeType: p.endsWith(".png") ? "image/png" : "image/jpeg", data: readFileSync(p).toString("base64") } }))];
  const res = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`, {
    method: "POST", signal: AbortSignal.timeout(90_000),
    headers: { "x-goog-api-key": process.env.GEMINI_API_KEY!, "Content-Type": "application/json" },
    body: JSON.stringify({ contents: [{ role: "user", parts }], generationConfig: { responseMimeType: "application/json", responseSchema: schema, ...(thinking ? { thinkingConfig: { thinkingLevel: thinking } } : {}) } }),
  });
  const reply: any = await res.json();
  if (!res.ok) throw new Error(`${model} ${res.status}: ${reply.error?.message ?? ""}`.slice(0, 300));
  const u = reply.usageMetadata ?? {}, [pin, pout] = PRICES[model] ?? [NaN, NaN];
  return {
    answer: JSON.parse((reply.candidates?.[0]?.content?.parts ?? []).filter((p: any) => !p.thought).map((p: any) => p.text ?? "").join("")),
    dollars: ((u.promptTokenCount ?? 0) * pin + ((u.candidatesTokenCount ?? 0) + (u.thoughtsTokenCount ?? 0)) * pout) / 1e6,
  };
}
