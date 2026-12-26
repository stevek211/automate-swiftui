import { type Canvas, CANVAS, SQUARE } from "./png.ts";
import { CABS, MARKET, type Spec } from "./spec.ts";

/// One picture of a car. The angle is also its style: 0 is an illustration for Garage, the others are studio photos.
interface View {
  camera: string[];
  /// What the checking model should see.
  check: string;
  /// An illustration rather than a photo.
  drawn?: boolean;
  /// Finished pictures whose style to match, in the car-references bucket. Kept in supabase/car-photos/style.
  examples?: string[];
  /// What to ask OpenAI for, and what to turn it into.
  size: string; canvas: Canvas;
}
const WIDE = { size: "1536x768", canvas: CANVAS }; // same shape as the finished picture, and a third cheaper than 1536x1024

/// To add one: describe it here, and add it to the app's CarAngle.
/// 0 front, 45 front three-quarter, 90 driver side, 135 rear three-quarter, 180 rear,
/// 225 opposite rear three-quarter, 270 passenger side, 315 opposite front three-quarter.
export const ANGLES: Record<number, View> = {
  0: {
    camera: [
      "Perfectly straight-on front view",
      "Zero horizontal rotation",
      "Near-orthographic projection",
      "Camera centered at headlight height",
      "Symmetrical composition",
      "Both side mirrors fully visible",
      "Front wheels pointing straight forward",
      "Entire vehicle visible, including tires",
      // Tall vans and trucks would touch the edge at 85%. placeCar scales every car to 85% afterwards.
      "Vehicle occupies approximately 75% of canvas width, with clear empty space on all four sides",
      "Consistent baseline across all vehicles",
    ],
    check: "a straight-on front view, with both headlights and both mirrors showing and neither side of the car visible",
    drawn: true, examples: ["style/garage-1.jpg", "style/garage-2.jpg"], size: "1024x1024", canvas: SQUARE,
  },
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
    ...WIDE,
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
    ...WIDE,
  },
};

const bullets = (lines: (string | false)[]) => lines.filter(Boolean).map((l) => `- ${l}`).join("\n");

/// "2018 to 2021", or "" when we don't know.
const years = (s: Spec) => s.look_from === null || s.look_to === null ? "" : s.look_from === s.look_to ? `${s.look_from}` : `${s.look_from} to ${s.look_to}`;

/// The illustrated look for Garage: Steve's own prompt, then what it took to match the two example pictures.
function drawingPrompt(s: Spec, angle: number): string {
  const rgb = s.color_rgb ? ` (approximately RGB ${s.color_rgb.join(", ")})` : "";
  return `Create a premium semi-realistic automotive vector-style illustration of the following vehicle.

VEHICLE
Year: ${s.year}
Make: ${s.make}
Model: ${s.model}
${s.trim && `Trim: ${s.trim}\n`}Body style: ${s.body_style}
${s.generation && `Generation: ${s.generation}\n`}${years(s) && `Front end: exactly as sold in ${MARKET} model years ${years(s)}, not the look from before or after those years\n`}Exterior paint: ${s.color_name}${rgb}

ART DIRECTION
${bullets([
    "Premium automotive mobile app illustration",
    "Semi-realistic 2D vector-style rendering",
    "Refined cel shading with subtle tonal transitions",
    "Clean, delicate outlines",
    "Simplified geometric reflections",
    "Controlled highlights defining body contours",
    "Realistic proportions with slightly simplified details",
    "Maintain a consistent visual identity across all vehicles",
  ])}

CAMERA AND COMPOSITION
${bullets(ANGLES[angle].camera)}

VEHICLE ACCURACY
${bullets([
    "Preserve the exact model year's exterior design",
    "Accurately represent the specified trim",
    "Preserve manufacturer-specific grille geometry",
    "Preserve authentic headlight and DRL signatures",
    "Include the correct manufacturer emblem",
    "Preserve original hood contours and bumper design",
    "Match the specified OEM paint color",
    "Maintain realistic vehicle dimensions and proportions",
  ])}

MATERIALS AND LIGHTING
${bullets([
    "Soft, neutral studio lighting",
    "Dark charcoal tinted windshield",
    "Subtle diagonal geometric windshield reflections",
    "Faint interior seat silhouettes",
    "Simplified metallic and chrome reflections",
    "Subtle white daytime running lights",
    "Dark rubber tires with minimal tread detail",
    "Tight, flattened contact shadow beneath the vehicle",
  ])}

OUTPUT
${bullets([
    "Transparent PNG with alpha channel",
    "Clean anti-aliased edges",
    "Optimized for mobile application thumbnails",
    "Maintain readability at 64 x 64 pixels",
  ])}

AVOID
${bullets([
    "Photorealistic photography",
    "Excessive reflections",
    "Cartoon or hand-drawn styling",
    "Thick black outlines",
    "Exaggerated proportions",
    "Three-quarter camera angles",
    "License plates",
    "Environmental backgrounds",
    "Dramatic lighting",
    "Glowing effects",
    "Text, watermarks or UI elements",
  ])}

STYLE, MOST IMPORTANT
${bullets([
    "Flat vector artwork, like an illustration drawn in Adobe Illustrator. NOT a 3D render and NOT a photo",
    "Every body panel is filled with 3 to 5 flat tones of the paint color, meeting at crisp, hard-edged, angular facets. No airbrushed gradients, no soft glossy reflections, no texture or grain",
    "One thin, even, dark outline around the whole car and its mirrors, and finer lines at the panel gaps",
    "Windshield: one flat charcoal shape with two hard-edged diagonal lighter bands and two barely visible flat seat headrests",
    "Headlights: flat white light strips and simple gray lens blocks. No glow",
    "Grille: this car's own openings, shape and pattern, drawn cleanly and flat. Where the real grille or the bars between its holes are painted in the body color, they stay in the body color",
    "Tires: flat near-black with a few vertical tread lines",
    "Shadow: one thin, flat, solid black shape on the ground under the car, tapering to a point just past each tire. Not blurred",
  ])}

STYLE EXAMPLES
${bullets([
    "The first two attached images are finished illustrations of two OTHER cars, a black SUV and a white sports car. Match their drawing style exactly: the same outlines, flat faceted shading, windshield bands, lights, tires and ground shadow, as if the same artist drew this car for the same set",
    "Take only the style from them. Never copy their shape, grille, lights, badge or color",
    "The style changes only how the car is drawn, never its design: the size, position and outline of every light, opening, badge and trim piece stay true to the real car",
  ])}`;
}

/// Built only from a resolved Spec, never from text a person typed. Changed it? Raise image_version in car_image_settings.
export function imagePrompt(s: Spec, angle: number): string {
  if (ANGLES[angle].drawn) return drawingPrompt(s, angle);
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
    // Asked for together with an empty background, so say plainly that the shadow stays. hasShadow checks for it.
    "ALWAYS include a soft contact shadow on the ground under the whole car: darkest where the tires touch and beneath the body, fading out smoothly just past the tires",
    "Clean, realistic body panel reflections",
  ])}

BACKGROUND
${bullets([
    "Fully transparent alpha background everywhere except the car and its soft shadow",
    "The shadow is partly transparent black directly on the transparent background. A car without it is unfinished",
    "No floor surface, ground color, reflection or horizon",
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
  }${years(s) && `, with the front end of model years ${years(s)},`}${s.cab && ` with the ${s.cab} (${CABS[s.cab]})`  } in ${s.color_name}, on a plain background. ${
    ANGLES[angle].drawn ? "It is an illustration on purpose. From this view some things can't be seen: for body_style and door_count, answer \"yes\" unless something is clearly wrong. " : ""
  }Answer for what you can see; use "unsure" when you can't tell.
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
