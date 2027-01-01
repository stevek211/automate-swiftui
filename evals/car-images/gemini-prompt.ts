// A prompt written for Gemini: short, says what to draw rather than what to avoid, and names each attached image.
// The facts are what a wrong picture usually misses. Claude wrote them from general knowledge and the reference photos, 2026-12-31.
export const FACTS: Record<string, { rgb: number[]; facts: string[] }> = {
  "accord": { rgb: [38, 62, 98], facts: ["black grille of thin horizontal bars over a diamond mesh, with a chrome H badge", "body-color mirrors and door handles"] },
  "f150-2024": { rgb: [140, 16, 30], facts: [
    "black grille with one slim chrome double bar running through the blue Ford oval",
    "dark headlights split by a slim amber bar, with plain reflectors above and below it and no bright white outline",
    "chrome mirror caps", "chrome front bumper with a black center section and small fog lights"] },
  "corolla": { rgb: [176, 179, 183], facts: ["wide black lower grille of horizontal bars, with a narrow black strip joining the headlights at the badge", "body-color mirrors"] },
  "m240i": { rgb: [74, 38, 88], facts: [
    "the small 2 Series Coupe front: wide, low kidney grille with rounded ends and vertical slats, framed in warm gray (Cerium Grey)",
    "single angular headlights, each with one lens and one daytime running light", "large triangular outer air intakes with warm gray trim", "warm gray mirror caps"] },
  "m2cs": { rgb: [16, 98, 176], facts: [
    "gloss black double-slat kidney grille with a small badge reading exactly \"M2 CS\" in its upper right corner",
    "headlights with two hexagonal white rings each", "round BMW badge on the nose of the hood, above the grille", "hood in the body color with a slim, wide black vent in the middle", "exposed carbon fiber roof, mirror caps and front lip", "gold ten-spoke wheels"] },
  "f150-2018": { rgb: [200, 18, 32], facts: [
    "the XLT grille: one thick chrome center bar with a slim black slot in it, reaching into the headlights on both sides, blue Ford oval in the middle, and dark mesh with one thin chrome strip above and below the bar",
    "plain halogen headlights with clear reflectors and an amber block at the inner side, with no bright white outline",
    "chrome front bumper, not painted, with a black center section and small round-cornered fog lights", "black mirror caps"] },
};

type Part = { text: string } | { image: string };
const list = (lines: string[]) => lines.map((l) => `- ${l}`).join("\n");

/// The request in order: what to make, then each image right after a line saying what it is for.
export function geminiParts(name: string, s: any, angle: number, style: string[], photos: string[], withFacts: boolean, f = FACTS[name]): Part[] {
  const car = [s.year, s.make, s.model, s.trim, s.cab, s.body_style].filter(Boolean).join(" ");
  const paint = s.color_name + (withFacts ? `, close to RGB ${f.rgb.join(", ")} in even light` : "");
  const facts = withFacts ? `\n\nThis exact car has:\n${list(f.facts)}` : "";
  const same = `${s.generation && ` (${s.generation})`}${s.look_from ? `, with the front end sold in ${s.look_from} to ${s.look_to}` : ""}`;
  const parts: Part[] = [];
  if (angle === 0) {
    parts.push({ text: `Draw a ${car}${same}, painted ${paint}, as a flat vector illustration for the garage screen of a car app. Its owner should recognize their exact car, and it must look like part of the same set as the two style examples.` });
    style.forEach((image, i) => parts.push({ text: `Style example ${i + 1}. Use it only for the drawing style, never for the car's design or color:` }, { image }));
    photos.forEach((image, i) => parts.push({ text: `Photo ${i + 1} of the real car. Use it only for the car's design (shape, grille, lights, bumper, mirrors, trim), never for color or style:` }, { image }));
    parts.push({ text: `Now draw the ${car}.${facts}

Drawing style, exactly as in the style examples:
- Each painted panel is 3 to 5 flat tones of the paint color that meet at crisp, straight, angular edges, like cut paper. Every tone is one solid color from edge to edge.
- One thin, even, dark outline around the car, and finer lines at the panel gaps.
- The windshield is filled in as one solid, dark charcoal shape, about RGB 45, 45, 48, like blacked-out glass in the style examples. Two diagonal bands of slightly lighter charcoal cross it. Two plain headrest shapes, barely lighter than the glass, are the only thing inside: the rear window, cabin light, mirror and steering wheel are hidden by the dark glass.
- The daytime running lights are flat white shapes. The lenses are simple gray blocks.
- The tires are flat near-black with a few vertical tread lines.
- One thin, flat, solid black shadow lies under the car and tapers to a point just past each tire.

View: perfectly straight on from the front at headlight height, symmetrical and without perspective, like a technical front elevation. Both mirrors and both front tires are fully visible, wheels straight ahead. The car fills about 75% of the width, with clear space on all four sides.

The maker's own badge is in its usual place on the hood or grille. The space where a license plate would go is clean bumper. The car is isolated on a transparent background with sharp, smooth edges.` });
  } else {
    parts.push({ text: `A photorealistic studio catalog photo of a ${car}${same}, factory stock, painted ${paint}, for a car app. Its owner should recognize their exact car.` });
    photos.forEach((image, i) => parts.push({ text: `Photo ${i + 1} of the real car. Copy its design exactly (shape, grille, lights, bumper, mirrors, wheels, badges, trim). The color, angle and lighting come from the text:` }, { image }));
    parts.push({ text: `Now make the photo of the ${car}.${facts}

View: front three-quarter, with the front of the car pointing left toward the camera. The car is turned about 30 degrees from a side view, so the driver's side fills most of the width while the whole grille and both headlights stay visible. Camera level at headlight height, 85 mm lens, front wheels straight ahead. The whole car is in the frame, about 75% of its width, with clear space on all four sides.

Light: large, soft studio lights that show the true paint color, with clean, gentle reflections along the body. The windows are lightly tinted, with the seats visible inside.

The maker's own badge is in its usual place on the hood or grille. The space where a license plate would go is clean bumper. The car is isolated on a transparent background with sharp, smooth edges. A soft contact shadow lies under it, semi-transparent black in the alpha channel: darkest at the tires and beneath the body, fading out just past the tires.` });
  }
  return parts;
}

export const GLASS = "Fill the windshield in as one solid, very dark charcoal shape, about RGB 42, 42, 45, crossed by two diagonal, slightly lighter bands. Only two plain headrest shapes, barely lighter than the glass, remain inside. Paint over the light rear window opening, the cabin mirror, the middle headrest and the steering wheel with the same dark charcoal.";
/// What to correct in a finished v3 picture, written by hand after looking at it.
export const FIXES: Record<string, string> = {
  "accord-0": GLASS,
  "corolla-0": GLASS,
  "m2cs-0": `${GLASS} Also lower the roof: make the windshield and roof together about a fifth less tall, so the coupe looks low and wide. Everything from the hood down stays as it is.`,
  "f150-2018-0": "Change only the thick chrome bar across the middle of the grille. It should be one single thick chrome bar, not two. A slim black slot runs along the middle of it on each side of the Ford oval, and stops well before the ends. At each end, next to the headlight, the bar has a small upright black mesh opening framed in chrome.",
};
export const fixParts = (id: string, picture: string, fix = FIXES[id]): Part[] => [
  { text: "Correct this finished illustration:" }, { image: picture },
  { text: `${fix}\n\nKeep every other part exactly the same: the car's position and size, outlines, flat shading, colors, badges, lights, shadow and transparent background.` },
];

/// The Corolla LE's headlights, written from photos of an LE. The v3 pictures had the SE and XSE ones.
const LE_LAMPS = "Each headlight is a deep wedge, tallest at its outer end and tapering to a point at the thin black strip beside the badge. The inner half, nearest the badge, is a clear lens over a plain chrome reflector with fine ribs. The outer half is a black housing with one small round projector lens. A band of amber runs along the lower outer edge. The lights are switched off, so every part of the lens is clear, chrome, black or amber.";
/// Home starts again from the app's own prompt and photos; Garage is corrected from the finished picture.
export const lampParts = (angle: number, prompt: string, photos: string[], picture: string): Part[] => angle === 45
  ? [{ text: `${prompt}\n\nHEADLIGHTS OF THIS TRIM\n${LE_LAMPS}` }, ...photos.map((image) => ({ image }))]
  : [{ text: "Correct this finished illustration:" }, { image: picture }, { text: "This photo shows the right headlights, on the same car in white:" }, { image: photos[0] },
    { text: `Redraw only the two headlights, as mirror images of each other, in the illustration's own flat style. ${LE_LAMPS} Replace the bright white L-shaped strip with these parts.\n\nKeep every other part exactly the same: the car's position and size, silver paint, outlines, flat shading, windshield, grille, badge, shadow and transparent background.` }];

/// The M2 CS Garage picture drawn again from Steve's photos (out/photos/m2cs), with the real car's proportions spelled out.
export const M2CS_FROM_PHOTOS = { rgb: [24, 108, 200], facts: [
  ...FACTS["m2cs"].facts.filter((f) => !f.includes("wheels")),
  "a low, wide coupe body: from the ground to the top of the roof it is only three quarters (0.76) as tall as the body is wide without the mirrors",
  "a shallow, strongly raked windshield: seen from the front, the glass is a wide, low band about a fifth of the car's total height, and the roof above it is a thin, gently curved sliver",
  "wide front fenders that bulge out past the cabin, which is clearly narrower than the body",
  "a wide lower mesh opening, a mesh opening in each outer corner with a slim vertical black slot beside it, and a thin carbon fiber lip along the bottom"] };
