// Round three: OpenAI as the app uses it today, against Gemini set up as proposed for the app. Costs money.
//   node --experimental-transform-types --env-file=../receipt-tests/service.env round-3.ts [part of a name...]
// Gemini: Home uses the app's prompt, Garage the prompt in gemini-prompt.ts without facts, then the glass is darkened if the cabin shows.
// We have photos of all ten cars. The first five are drawn with them, the other five without. One try each.
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
(globalThis as any).Deno = { env: { get: (k: string) => process.env[k] } };
const fn = "../../supabase/functions/car-image/";
const { ask: askApp, makeImage } = await import(fn + "openai.ts");
const { ANGLES, CHECK_SCHEMA, checkPrompt, imagePrompt } = await import(fn + "prompt.ts");
const { referencePrompt } = await import(fn + "references.ts");
const { decodePNG, encodePNG, findCar, hasShadow, onGray, placeCar } = await import(fn + "png.ts");
import { ask } from "./text-models.ts";
import { gemini, geminiDollars } from "./gemini-image.ts";
import { fixParts, geminiParts, GLASS } from "./gemini-prompt.ts";

const PHOTOS = "../../.claude/worktrees/openai-car-images/supabase/car-photos/", STYLE = "../../supabase/car-photos/", OUT = "out/round-3";
mkdirSync(OUT, { recursive: true });
const LIMIT = 3.5; // dollars
const SETS = JSON.parse(readFileSync(PHOTOS + "cars.json", "utf8"));
export const CARS3: [string, string, boolean][] = [ // photo set, paint, whether the photos are sent
  ["2023-honda-cr-v-ex-l", "Meteorite Gray Metallic", true], ["2024-ford-bronco-outer-banks", "Cactus Gray", true],
  ["2025-kia-k4-lx", "Wave Blue", true], ["2024-hyundai-santa-fe-calligraphy", "Rockwood Green", true], ["2025-toyota-prius-le", "Cutting Edge silver", true],
  ["2024-ford-mustang-gt", "Vapor Blue Metallic", false], ["2022-chevrolet-silverado-1500-wt", "Summit White", false],
  ["2025-toyota-tacoma-sr", "Celestial Silver Metallic", false], ["2021-toyota-sienna-le", "Sunset Bronze Mica", false],
  ["2024-lexus-rx-f-sport-performance", "Eminent White Pearl", false],
];
/// Real height and width without mirrors, in inches (auto123's page for the K4 LX; Ford's 2024 spec sheet).
const SIZES: Record<string, [number, number]> = { "2025-kia-k4-lx": [55.9, 72.8], "2024-ford-mustang-gt": [55, 75.4] };
/// The "sized" maker: Gemini's Garage request with the car's real proportions, and only the low car as a style example.
function sizedParts(name: string, spec: any, style: string[], photos: string[]) {
  const [tall, wide] = SIZES[name], share = (tall / wide).toFixed(2), parts: any[] = geminiParts(name, spec, 0, style.slice(1), photos, false);
  const last = parts.at(-1);
  last.text = last.text.replace("\n\nDrawing style,", `\n\nProportions, which matter as much as the design: the real car is ${tall} inches tall and ${wide} inches wide without its mirrors. From the ground under the tires to the top of the roof, the drawing is ${share} times as tall as the body is wide. It is a low, wide car: the windshield is a shallow band, the roof above it is a thin sliver, and the body is much wider than it is tall.\n\nDrawing style,`);
  if (!last.text.includes("Proportions,")) throw new Error("the prompt changed");
  parts[0].text = parts[0].text.replace("the two style examples", "the style example");
  last.text = last.text.replaceAll("the style examples", "the style example");
  return parts;
}
let spent = 0;
const wanted = process.argv.slice(2);
async function one(name: string, paint: string, sent: boolean, angle: number, maker: string) {
  const id = `${name}-${angle}-${maker}`;
  if (existsSync(`${OUT}/${id}.json`) || (wanted.length && !wanted.some((w) => id.includes(w)))) return;
  if (maker === "sized" && (angle !== 0 || !SIZES[name])) return;
  if (spent > LIMIT) return console.log(id, "skipped: spending limit");
  const set = SETS.find((s: any) => s.id === name), { size, canvas, drawn, examples = [] } = ANGLES[angle];
  const spec: any = { real_car: true, year: set.year, make: set.make, model: set.models[0], trim: set.trims[0], body_style: set.body, color_name: paint,
    cab: set.cab ?? "", generation: "", look_from: set.from, look_to: set.to, color_rgb: null, paint_code: null, color_source: "model", shades: [] };
  const style = examples.map((e: string) => STYLE + e), photos = sent ? [1, 2].map((n) => `${PHOTOS}files/${name}/${n}.jpg`) : [];
  const prompt = imagePrompt(spec, angle) + (sent ? referencePrompt(spec, { set: { cab: set.cab ?? "", extras: set.extras ?? "" }, sameTrim: true, sameCab: true } as any, angle) : "");
  const log: any = { id, name, angle, maker, sent, dollars: 0 }, began = Date.now(), files = [...style, ...photos];
  const place = async (png: Uint8Array) => {
    const pixels = await decodePNG(png), box = findCar(pixels, canvas.shape);
    if ("problem" in box) throw new Error(box.problem);
    return placeCar(pixels, box, canvas);
  };
  try {
    let png: Uint8Array;
    if (maker === "openai") {
      const made = await makeImage(prompt, size, files.map((f) => new Blob([readFileSync(f)], { type: "image/jpeg" })));
      png = made.png; log.dollars += made.dollars;
    } else {
      const made = await gemini(angle === 0 ? (maker === "sized" ? sizedParts(name, spec, style, photos) : geminiParts(name, spec, 0, style, photos, false)) : [{ text: prompt }, ...photos.map((image) => ({ image }))], size);
      png = made.png; log.dollars += geminiDollars(made.usage);
    }
    writeFileSync(`${OUT}/${id}-raw.png`, png);
    if (maker !== "openai" && angle === 0) {
      writeFileSync(`${OUT}/${id}-first.png`, await encodePNG(onGray(await place(png))));
      const seen = await ask("gemini-helium", "This is a flat illustration of a car from the front. Its windshield should be nearly solid dark charcoal, with two diagonal bands and two faint front headrests at most. Is a lighter rear window opening, a cabin mirror or a steering wheel visible through the windshield?",
        { type: "object", required: ["visible"], properties: { visible: { type: "boolean" } } }, [`${OUT}/${id}-first.png`], "low");
      log.dollars += seen.dollars; log.glass = seen.answer.visible;
      if (log.glass) {
        const fixed = await gemini(fixParts("", `${OUT}/${id}-raw.png`, GLASS), size);
        png = fixed.png; log.dollars += geminiDollars(fixed.usage);
        writeFileSync(`${OUT}/${id}-raw2.png`, png);
      }
    }
    log.seconds = Math.round((Date.now() - began) / 1000);
    spent += log.dollars;
    const placed = await place(png);
    writeFileSync(`${OUT}/${id}.png`, await encodePNG(placed));
    if (!drawn) log.shadow = hasShadow(placed);
    const checked = await askApp({ name: "checks", schema: CHECK_SCHEMA, text: checkPrompt(spec, angle), png: await encodePNG(onGray(placed)) }, 60_000);
    log.checks = checked.answer; spent += checked.dollars; log.checking = checked.dollars;
  } catch (e: any) { log.problem = e.message; }
  writeFileSync(`${OUT}/${id}.json`, JSON.stringify(log, null, 1));
  const bad = Object.entries(log.checks ?? {}).filter(([, v]) => v === "no" || v === "unsure").map(([k, v]) => `${k}:${v}`).join();
  console.log(id, log.seconds + "s", (log.dollars * 100).toFixed(1) + "c", log.glass ? "glass darkened" : "", log.shadow === false ? "NO SHADOW" : "", log.problem ?? "", bad, bad ? log.checks.note : "");
}
const queue = (maker: string) => CARS3.flatMap(([n, p, s]) => [45, 0].map((a) => () => one(n, p, s, a, maker)));
await Promise.all(["openai", "gemini", "sized"].flatMap((m) => { const jobs = queue(m); return Array.from({ length: 10 }, async () => { for (let j; (j = jobs.shift());) await j(); }); }));
console.log(`about $${spent.toFixed(2)} this run`);
