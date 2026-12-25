import { CABS, MARKET, type Spec } from "./spec.ts";

/// One entry per camera angle, the same two IMAGIN gave us. To add one: describe it here, and add it to the app's CarAngle.
/// 0 front, 45 front three-quarter, 90 driver side, 135 rear three-quarter, 180 rear,
/// 225 opposite rear three-quarter, 270 passenger side, 315 opposite front three-quarter.
export const ANGLES: Record<number, { camera: string[]; check: string }> = {
  45: {
    camera: [
      "Front three-quarter view, showing the front and the driver's side",
      "Front of vehicle pointing to the left of the picture and toward the camera",
      "Rear of vehicle to the right, farther away",
      "Vehicle rotated about 30 degrees from a pure side view: the driver's side fills most of the width, with the full grille and both headlights still visible",
      "Camera at about headlight height, level, with a long lens (about 85 mm)",
      "Front wheels pointing straight ahead",
      // From the front corner an SUV is nearly as tall as the canvas, and one that touches the edge is thrown away.
      // The size here doesn't matter: placeCar scales every car to the same width afterwards.
      "Vehicle occupying at most 75% of canvas width and 80% of canvas height, with clear empty space on all four sides",
    ],
    check: "a front three-quarter view with the front of the car pointing to the LEFT of the picture",
  },
  90: {
    camera: [
      "Exact 90-degree driver-side profile",
      "Front of vehicle facing left",
      "Rear of vehicle facing right",
      "Camera perpendicular to the vehicle",
      "Camera positioned at door-handle height",
      "Minimal perspective distortion",
      "Both visible wheels perfectly circular",
      "Wheels pointing straight",
      "Vehicle occupying approximately 90% of canvas width",
    ],
    check: "an exact side profile with the front of the car pointing to the LEFT of the picture",
  },
};

const bullets = (lines: (string | false)[]) => lines.filter(Boolean).map((l) => `- ${l}`).join("\n");

/// "2018 to 2021", or "" when we don't know.
const years = (s: Spec) => s.look_from === null || s.look_to === null ? "" : s.look_from === s.look_to ? `${s.look_from}` : `${s.look_from} to ${s.look_to}`;

/// Built only from a resolved Spec, never from text a person typed. Changed it? Raise image_version in car_image_settings.
export function imagePrompt(s: Spec, angle: number): string {
  const car = [s.year, s.make, s.model, s.trim, s.body_style].filter(Boolean).join(" ");
  const rgb = s.color_rgb ? ` (approximately RGB ${s.color_rgb.join(", ")})` : "";
  return `Generate a photorealistic automotive studio product image of a ${car}.

VEHICLE SPECIFICATIONS
${bullets([
    `Market: ${MARKET}`,
    `Exterior color: ${s.color_name}${rgb}`,
    s.paint_code !== null && `Manufacturer paint code: ${s.paint_code}`,
    s.generation !== "" && `Generation: ${s.generation}`,
    years(s) !== "" && `Front end exactly as sold in model years ${years(s)} (grille, headlights and bumper), not the look from before or after those years`,
    s.cab !== "" && `Cab: ${s.cab}, ${CABS[s.cab]}`,
    "Factory-stock configuration",
    "Correct model year and vehicle generation",
    "Correct trim-specific exterior styling",
    "Original manufacturer wheels and tire proportions",
    "Accurate headlights, taillights, grille, mirrors, door handles, body panels and badges",
    "Correct factory ride height",
  ])}

CAMERA AND COMPOSITION
${bullets([
    ...ANGLES[angle].camera,
    "Entire vehicle visible without cropping",
    "Vehicle horizontally centered",
    "Consistent ground alignment across all vehicles",
  ])}

LIGHTING AND MATERIALS
${bullets([
    "Premium automotive configurator photography",
    "Professional soft studio lighting",
    "Realistic paint finish and metallic reflections",
    "Preserve the intended manufacturer paint color",
    "Realistic glass and interior visibility",
    "Subtle natural contact shadow beneath tires",
    "Clean, realistic body panel reflections",
  ])}

BACKGROUND
${bullets([
    "Fully transparent alpha background",
    "No visible floor or horizon",
    "No scenery or environment",
    "No people",
    "No license plates",
    "No text overlays or watermarks",
  ])}

RESTRICTIONS
${bullets([
    "No aftermarket modifications",
    "No inaccurate performance packages",
    "No exaggerated body proportions",
    "No custom wheels",
    "No unnecessary accessories",
    "No artistic stylization",
  ])}

OUTPUT
${bullets([
    "Photorealistic automotive catalog quality",
    "Landscape composition",
    "Transparent PNG",
    "Consistent visual appearance across every vehicle generated for the application",
  ])}`;
}

const YES_NO = { type: "string", enum: ["yes", "no", "unsure"] };
const QUESTIONS = ["right_car", "body_style", "door_count", "color", "view", "whole_car", "undistorted"] as const;
export type Checks = Record<(typeof QUESTIONS)[number], "yes" | "no" | "unsure"> & { note: string };

export const CHECK_SCHEMA = {
  type: "object", additionalProperties: false, required: [...QUESTIONS, "note"],
  properties: { ...Object.fromEntries(QUESTIONS.map((q) => [q, YES_NO])), note: { type: "string" } },
};

export const checkPrompt = (s: Spec, angle: number) =>
  `This picture should show a ${[s.year, s.make, s.model, s.trim, s.body_style].filter(Boolean).join(" ")}${
    s.generation && ` (${s.generation})`
  }${years(s) && `, with the front end of model years ${years(s)},`}${s.cab && ` with the ${s.cab} (${CABS[s.cab]})`  } in ${s.color_name}, on a plain background. Answer for what you can see; use "unsure" when you can't tell.
- right_car: does it look like that make, model and generation?
- body_style: is it a ${s.body_style}?
- door_count: is the number of doors on this side right for that car?
- color: is the paint roughly ${s.color_name}?
- view: is it ${ANGLES[angle].check}?
- whole_car: is the entire car in the picture, nothing cut off?
- undistorted: is it free of obvious faults such as extra or missing wheels, melted parts, plates, or stray text?
- note: one short sentence on anything wrong, or "".`;

/// A clear fault is remade. Doubts, and whether it is the right generation (which a small model gets wrong), go to a person.
export function verdict(c: Checks): "pass" | "review" | "reject" {
  const { right_car, note: _, ...rest } = c;
  if (Object.values(rest).includes("no")) return "reject";
  return right_car !== "yes" || Object.values(rest).includes("unsure") ? "review" : "pass";
}
