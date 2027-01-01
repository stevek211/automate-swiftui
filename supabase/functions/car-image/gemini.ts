// Makes car pictures with Google's Gemini. Secret: GEMINI_API_KEY. Without it, OpenAI makes them all.
// Models and prices checked 2026-12-31: https://ai.google.dev/gemini-api/docs/pricing
// The wording and the steps come from the trials in evals/car-images.
import { Buffer } from "node:buffer";
import { OpenAIError } from "../_shared/openai.ts";
import { ANGLES, imagePrompt } from "./prompt.ts";
import { type Reference, referencePrompt } from "./references.ts";
import type { Spec } from "./spec.ts";

export const GEMINI_IMAGE_MODEL = "gemini-nano-banana-3";
const TEXT_MODEL = "gemini-helium";
/// Dollars per million tokens. A 2K picture is 1,680 of the image kind.
const PRICE = { in: 1.5, text: 7.5, image: 30 }, PICTURE_TOKENS = 1680;
const HOST = "https://generativelanguage.googleapis.com/v1beta/";

export const hasGemini = () => !!Deno.env.get("GEMINI_API_KEY");

/// The same kind of error as OpenAI's, so the caller treats both alike.
export class GeminiError extends OpenAIError {}

/// `base64` is a picture from Gemini going back to it as it came. The server stops a worker after 2 seconds of computing, for
/// Home and Garage together, so Gemini's big pictures are never converted or decoded more than once.
type Part = { text: string } | { image: Blob } | { base64: string };

// deno-lint-ignore no-explicit-any
async function post(path: string, body: object, timeoutMs: number): Promise<any> {
  let res: Response;
  try {
    res = await fetch(HOST + path, {
      method: "POST", body: JSON.stringify(body), signal: AbortSignal.timeout(Math.max(timeoutMs, 1)),
      headers: { "x-goog-api-key": Deno.env.get("GEMINI_API_KEY")!, "Content-Type": "application/json", "Api-Revision": "2026-05-20" },
    });
    if (res.ok) return await res.json();
  } catch (e) {
    throw new GeminiError(`Gemini: ${e instanceof Error ? e.message : e}`, false, "no answer"); // may still be charged
  }
  const detail = await res.json().catch(() => null);
  throw new GeminiError(`Gemini: ${res.status} ${detail?.error?.message ?? ""}`.slice(0, 300), res.status !== 400, `answered ${res.status}`);
}

async function picture(parts: Part[], square: boolean, timeoutMs: number): Promise<{ base64: string; dollars: number }> {
  const input = await Promise.all(parts.map(async (p) => "text" in p ? { type: "text", text: p.text }
    : "base64" in p ? { type: "image", mime_type: "image/png", data: p.base64 }
    : { type: "image", mime_type: p.image.type || "image/jpeg", data: Buffer.from(await p.image.arrayBuffer()).toString("base64") }));
  const reply = await post("interactions", {
    model: GEMINI_IMAGE_MODEL, store: false, input,
    response_format: { type: "image", background: "transparent", mime_type: "image/png", image_size: "2K", aspect_ratio: square ? "1:1" : "16:9" },
  }, timeoutMs);
  const u = reply.usage ?? {}, data = (reply.steps ?? [])
    .flatMap((s: { type: string; content?: { type: string; data?: string }[] }) => s.type === "model_output" ? s.content ?? [] : [])
    .find((c: { type: string }) => c.type === "image")?.data;
  const pictureTokens = data ? PICTURE_TOKENS : 0;
  const text = Math.max(0, (u.total_output_tokens ?? pictureTokens) - pictureTokens) + (u.total_thought_tokens ?? 0);
  const dollars = ((u.total_input_tokens ?? 0) * PRICE.in + text * PRICE.text + pictureTokens * PRICE.image) / 1e6;
  if (!data) throw new GeminiError("Gemini: no picture in the reply", false, "no picture in the reply", dollars);
  return { base64: data, dollars };
}

async function ask<T>(text: string, properties: Record<string, { type: string }>, png?: string): Promise<{ answer: T; dollars: number }> {
  const reply = await post(`models/${TEXT_MODEL}:generateContent`, {
    contents: [{ role: "user", parts: [{ text }, ...(png ? [{ inlineData: { mimeType: "image/png", data: png } }] : [])] }],
    generationConfig: {
      responseMimeType: "application/json", responseSchema: { type: "object", required: Object.keys(properties), properties },
      thinkingConfig: { thinkingLevel: "low" },
    },
  }, 15_000);
  const u = reply.usageMetadata ?? {};
  const answer = (reply.candidates?.[0]?.content?.parts ?? []).filter((p: { thought?: boolean }) => !p.thought).map((p: { text?: string }) => p.text ?? "").join("");
  return {
    answer: JSON.parse(answer),
    dollars: ((u.promptTokenCount ?? 0) * PRICE.in + ((u.candidatesTokenCount ?? 0) + (u.thoughtsTokenCount ?? 0)) * PRICE.text) / 1e6,
  };
}

/// Height and width in inches. Without them Gemini draws low cars as tall as SUVs from the front.
export interface Size { height: number; width: number }
const believable = (s: Size) => s.height > 40 && s.height < 120 && s.width > 55 && s.width < 100;
const isLow = (s: Size | null) => !!s && s.height / s.width < 0.85;

/// The Garage illustration: what to draw, then each image right after a line saying what it is for.
export function garageParts(s: Spec, style: Blob[], found: { reference: Reference; photos: Blob[] } | null, size: Size | null): Part[] {
  const car = [s.year, s.make, s.model, s.trim, s.cab, s.body_style].filter(Boolean).join(" ");
  const paint = s.color_name + (s.color_rgb ? ` (approximately RGB ${s.color_rgb.join(", ")})` : "");
  const same = (s.generation && ` (${s.generation})`) + (s.look_from ? `, with the front end sold in ${s.look_from} to ${s.look_to ?? s.look_from}` : "");
  // The first example is a tall SUV, which would pull a low car upward.
  const examples = isLow(size) ? style.slice(1) : style;
  const proportions = size
    ? `\n\nProportions, which matter as much as the design: the real car is ${size.height} inches tall and ${size.width} inches wide without its mirrors. From the ground under the tires to the top of the roof, the drawing is ${(size.height / size.width).toFixed(2)} times as tall as the body is wide.${isLow(size) ? " It is a low, wide car: the windshield is a shallow band and the roof above it is a thin sliver." : ""}`
    : "";
  return [
    { text: `Draw a ${car}${same}, painted ${paint}, as a flat vector illustration for the garage screen of a car app. Its owner should recognize their exact car, and it must look like part of the same set as the style examples.` },
    ...examples.flatMap((image, i) => [{ text: `Style example ${i + 1}. Use it only for the drawing style, never for the car's design or color:` }, { image }]),
    ...(found?.photos ?? []).flatMap((image, i) => [{ text: `Photo ${i + 1} of the real car. Use it only for the car's design (shape, grille, lights, bumper, mirrors, trim), never for color or style:` }, { image }]),
    { text: `Now draw the ${car}.${proportions}

Drawing style, exactly as in the style examples:
- Each painted panel is 3 to 5 flat tones of the paint color that meet at crisp, straight, angular edges, like cut paper. Every tone is one solid color from edge to edge.
- One thin, even, dark outline around the car, and finer lines at the panel gaps.
- The windshield is filled in as one solid, dark charcoal shape, about RGB 45, 45, 48, like blacked-out glass in the style examples. Two diagonal bands of slightly lighter charcoal cross it. Two plain headrest shapes, barely lighter than the glass, are the only thing inside: the rear window, cabin light, mirror and steering wheel are hidden by the dark glass.
- The daytime running lights are flat white shapes. The lenses are simple gray blocks.
- The tires are flat near-black with a few vertical tread lines.
- One very thin, flat, solid black shadow lies on the ground, only a sliver tall, and tapers to a point just past each tire. Between the tires, clear empty background shows between the shadow and the underside of the car.

View: perfectly straight on from the front at headlight height, symmetrical and without perspective, like a technical front elevation. Both mirrors and both front tires are fully visible, wheels straight ahead. The car fills about 75% of the width, with clear space on all four sides.

The maker's own badge is in its usual place on the hood or grille. The space where a license plate would go is clean bumper. The car is isolated on a transparent background with sharp, smooth edges.${found ? referencePrompt(s, found.reference, 0) : ""}` },
  ];
}

const DARKEN = "Fill the windshield in as one solid, very dark charcoal shape, about RGB 42, 42, 45, crossed by two diagonal, slightly lighter bands. Only two plain headrest shapes, barely lighter than the glass, remain inside. Paint over the light rear window opening, the cabin mirror, the middle headrest and the steering wheel with the same dark charcoal.\n\nKeep every other part exactly the same: the car's position and size, outlines, flat shading, colors, badges, lights, shadow and transparent background.";

/// Gemini's picture of the car. `spend` is told each cost as it happens, so nothing is lost if a later step fails.
export async function makeGeminiImage(
  s: Spec, angle: number, style: Blob[], found: { reference: Reference; photos: Blob[] } | null, timeoutMs: number, spend: (dollars: number) => void,
): Promise<Uint8Array> {
  const until = Date.now() + timeoutMs, left = () => until - Date.now(), { drawn } = ANGLES[angle];
  const bytes = (base64: string) => new Uint8Array(Buffer.from(base64, "base64"));
  if (!drawn) {
    const prompt = imagePrompt(s, angle) + (found ? referencePrompt(s, found.reference, angle) : "");
    const made = await picture([{ text: prompt }, ...(found?.photos ?? []).map((image) => ({ image }))], false, left());
    spend(made.dollars);
    return bytes(made.base64);
  }
  // Neither helper is worth losing the picture over: each is skipped if it goes wrong.
  let size: Size | null = null;
  try {
    const { answer, dollars } = await ask<Size>(
      `US-market ${[s.year, s.make, s.model, s.trim, s.cab, s.body_style].filter(Boolean).join(" ")}: overall height, and overall width without the mirrors, in inches, from the maker's published specifications.`,
      { height: { type: "number" }, width: { type: "number" } });
    spend(dollars);
    if (believable(answer)) size = answer;
  } catch (e) { console.error("car size:", e instanceof Error ? e.message : e); }

  const made = await picture(garageParts(s, style, found, size), true, left());
  spend(made.dollars);
  try {
    const { answer, dollars } = await ask<{ visible: boolean }>(
      "This is a flat illustration of a car from the front. Its windshield should be nearly solid dark charcoal, with two diagonal bands and two faint front headrests at most. Is a lighter rear window opening, a cabin mirror or a steering wheel visible through the windshield?",
      { visible: { type: "boolean" } }, made.base64);
    spend(dollars);
    if (!answer.visible) return bytes(made.base64);
    const darker = await picture([
      { text: "Correct this finished illustration:" }, { base64: made.base64 }, { text: DARKEN },
    ], true, left());
    spend(darker.dollars);
    return bytes(darker.base64);
  } catch (e) {
    if (e instanceof GeminiError && !e.free) spend(e.dollars || 0.07); // it may have been charged
    console.error("darkening the glass:", e instanceof Error ? e.message : e);
    return bytes(made.base64);
  }
}
