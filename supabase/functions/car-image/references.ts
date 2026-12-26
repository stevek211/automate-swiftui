// Chooses which photos of real cars go with a request, and what to say about them. No network calls here.
import { ANGLES } from "./prompt.ts";
import { slug, type Spec } from "./spec.ts";

/// A row of car_reference_sets.
export interface ReferenceSet {
  id: string; make: string; models: string[]; trims: string[]; body_style: string; cab: string;
  year_from: number; year_to: number; only_this_trim: boolean; extras: string; license: string;
}
export interface Reference { set: ReferenceSet; sameTrim: boolean; sameCab: boolean }

/// A hybrid is matched to the ordinary car, and the driven wheels say nothing about looks.
const modelName = (text: string) => slug(text).replace(/_hybrid$/, "");
const trimName = (text: string) => slug(text).split("_").filter((w) => !/^(awd|fwd|rwd|4wd|2wd|4x4|4x2)$/.test(w)).join("_");

/// The photos closest to this car, or null when none are close enough to help.
export function pickReference(s: Spec, sets: ReferenceSet[]): Reference | null {
  const score = (r: Reference) => (r.sameTrim ? 2 : 0) + (r.sameCab ? 1 : 0);
  return sets
    .filter((r) => slug(r.make) === slug(s.make) && r.models.some((m) => modelName(m) === modelName(s.model)) &&
      r.body_style === s.body_style && r.year_from <= s.year && s.year <= r.year_to)
    .map((set) => ({
      set,
      sameTrim: set.trims.some((t) => trimName(t) === trimName(s.trim)),
      sameCab: !s.cab || !set.cab || s.cab === set.cab,
    }))
    .filter((r) => r.sameTrim || !r.set.only_this_trim)
    .sort((a, b) => score(b) - score(a) || a.set.id.localeCompare(b.set.id))[0] ?? null;
}

/// Added to the end of the image prompt when photos are sent with it.
export function referencePrompt(s: Spec, { set, sameTrim, sameCab }: Reference, angle: number): string {
  return `

REFERENCE PHOTOS
${[
    `${ANGLES[angle].examples ? "The images after the style examples are photos of" : "The attached photos show"} this exact model. Copy its body shape, proportions, grille, bumper, lights, mirrors, door handles, badges, dark trim and wheel design from them exactly. Where they disagree with what you remember of this car, the photos are right.`,
    "Take nothing else from them. Ignore their paint color, camera angle, lighting, reflections, weather, background and anything in front of the car. Plain gray boxes hide license plates and people: leave that area clean, as on a car without a plate.",
    "Paint the car in the exterior color given above. Parts painted in the body color in the photos (door handles, mirrors, bumpers, trim) take that color too, and so does the roof, unless the photos clearly show a roof in a second color. A sunroof or a reflection is not a second color. Parts that are black, dark gray, chrome or bare plastic in the photos stay exactly as they are, including black mirrors and black badges.",
    ANGLES[angle].drawn && "The photos decide what the car looks like, not how it is drawn. Keep the illustration style, straight-on view and lighting described above.",
    !sameTrim && s.trim && `The photos show a different trim of this car. Take the body, lights and front end from them. Do NOT copy the wheels: they belong to the other trim. Give the car the factory alloy wheels of the ${s.trim}, and its badges and trim pieces.`,
    !sameCab && `The photos show the ${set.cab}. Take the front end and styling from them, but give the truck the ${s.cab} described above, with the right doors and side windows.`,
    set.extras && `The photographed car has options most don't: ${set.extras}. Leave those out and show the car without them.`,
  ].filter(Boolean).map((l) => `- ${l}`).join("\n")}`;
}
