// Makes the same car pictures with OpenAI and Gemini, using the app's own prompts, checks and placing. Costs money.
//   node --experimental-transform-types --env-file=../receipt-tests/service.env compare.ts [part of a name...]
//   MAKERS=v2f node ...   which to make: openai, gemini (the app's prompt), or the Gemini prompt in gemini-prompt.ts:
//                          v2, v2f (with facts about the car), v2fh (with facts and high thinking)
//                          v3 is v2f after fixing the glass and badge wording; the v2 ones were made before that.
//                          v3fix corrects the v3 pictures listed in FIXES.
//                          lamps gives the Corolla LE its own headlights.
//                          m2a draws the M2 CS Garage picture from Steve's photos; m2b darkens its glass.
// Pictures already in out/ are not made again. Nothing is uploaded to our database. No second tries.
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
(globalThis as any).Deno = { env: { get: (k: string) => process.env[k] } };
const fn = "../../supabase/functions/car-image/";
const { ask, makeImage } = await import(fn + "openai.ts");
const { ANGLES, CHECK_SCHEMA, checkPrompt, imagePrompt } = await import(fn + "prompt.ts");
const { referencePrompt } = await import(fn + "references.ts");
const { decodePNG, encodePNG, findCar, hasShadow, onGray, placeCar } = await import(fn + "png.ts");

const { gemini, geminiDollars } = await import("./gemini-image.ts");
const { fixParts, FIXES, GLASS, geminiParts, lampParts, M2CS_FROM_PHOTOS } = await import("./gemini-prompt.ts");

const PHOTOS = process.env.CAR_PHOTOS ?? "../../.claude/worktrees/openai-car-images/supabase/car-photos/files";
const STYLE = "../../supabase/car-photos/";
const LIMIT = 3; // dollars, per run

const car = (year: number, make: string, model: string, trim: string, body_style: string, color_name: string, more = {}) => ({
  real_car: true, year, make, model, trim, body_style, color_name, generation: "", cab: "", look_from: null, look_to: null,
  color_rgb: null, paint_code: null, color_source: "model", shades: [], ...more,
});
const CARS: Record<string, { spec: any; photos?: string; cab?: string }> = {
  "accord": { spec: car(2023, "Honda", "Accord", "EX", "Sedan", "Canyon River Blue Metallic", { look_from: 2023, look_to: 2025 }), photos: "2023-honda-accord-ex" },
  "f150-2024": { spec: car(2024, "Ford", "F-150", "XLT", "Truck", "Rapid Red Metallic", { cab: "Crew Cab", look_from: 2024, look_to: 2026 }), photos: "2024-ford-f-150-xlt" },
  "corolla": { spec: car(2025, "Toyota", "Corolla", "LE", "Sedan", "Classic Silver Metallic", { look_from: 2023, look_to: 2026 }), photos: "2025-toyota-corolla-le" },
  "m240i": { spec: car(2023, "BMW", "M240i", "", "Coupe", "Thundernight Metallic", { generation: "G42" }) },
  "m2cs": { spec: car(2020, "BMW", "M2", "CS", "Coupe", "Misano Blue Metallic", { generation: "F87, LCI facelift" }) },
  "f150-2018": { spec: car(2018, "Ford", "F-150", "XLT", "Truck", "Race Red", { cab: "Crew Cab", look_from: 2018, look_to: 2020 }) },
};

const MAKERS = (process.env.MAKERS ?? "openai,gemini").split(",");
if (MAKERS.some((m) => !["openai", "gemini", "v2", "v2f", "v2fh", "v3", "v3fix", "lamps", "m2a", "m2b"].includes(m))) throw new Error("unknown maker");
mkdirSync("out", { recursive: true });
const wanted = process.argv.slice(2);
let spent = 0;
async function one(name: string, angle: number, maker: string) {
  const id = `${name}-${angle}-${maker}`;
  if (existsSync(`out/${id}.json`) || (wanted.length && !wanted.some((w) => id.includes(w)))) return;
  if (maker === "v3fix" && !FIXES[`${name}-${angle}`]) return;
  if (/^m2[ab]$/.test(maker) && `${name}-${angle}` !== "m2cs-0") return;
  if (maker === "lamps" && name !== "corolla") return;
  if (spent > LIMIT) return console.log(id, "skipped: spending limit");
  const { spec, photos } = CARS[name], { size, canvas, examples = [], drawn } = ANGLES[angle];
  const files = [...examples.map((e: string) => STYLE + e), ...(photos ? [1, 2].map((n) => `${PHOTOS}/${photos}/${n}.jpg`) : [])];
  const blobs = files.map((f) => new Blob([readFileSync(f)], { type: "image/jpeg" }));
  const reference = { set: { cab: spec.cab, extras: "" }, sameTrim: true, sameCab: true };
  const prompt = imagePrompt(spec, angle) + (photos ? referencePrompt(spec, reference, angle) : "");
  const log: any = { id, name, angle, maker, photos: !!photos }, began = Date.now();
  try {
    const made = maker === "openai" ? await makeImage(prompt, size, blobs)
      : maker === "gemini" ? await gemini([{ text: prompt }, ...files.map((image) => ({ image }))], size)
      : maker === "m2b" ? await gemini(fixParts("", `out/m2cs-0-m2a-raw.png`, GLASS), size)
      : maker === "m2a" ? await gemini(geminiParts(name, spec, 0, files, [1, 2].map((n) => `out/photos/m2cs/${n}.jpg`), true, M2CS_FROM_PHOTOS), size)
      : maker === "lamps" ? await gemini(lampParts(angle, prompt, files.slice(examples.length), `out/${name}-${angle}-v3fix-raw.png`), size)
      : maker === "v3fix" ? await gemini(fixParts(`${name}-${angle}`, `out/${name}-${angle}-v3-raw.png`), size)
      : await gemini(geminiParts(name, spec, angle, files.slice(0, examples.length), files.slice(examples.length), maker !== "v2"), size, maker === "v2fh" ? "high" : undefined);
    log.seconds = Math.round((Date.now() - began) / 1000);
    log.usage = made.usage;
    spent += log.dollars = made.dollars ?? geminiDollars(made.usage);
    writeFileSync(`out/${id}-raw.png`, made.png);
    try {
      const pixels = await decodePNG(made.png);
      log.size = `${pixels.width}x${pixels.height}`;
      const box = findCar(pixels, canvas.shape);
      if ("problem" in box) throw new Error(box.problem);
      const placed = placeCar(pixels, box, canvas);
      writeFileSync(`out/${id}.png`, await encodePNG(placed));
      if (!drawn) log.shadow = hasShadow(placed);
      const checked = await ask({ name: "checks", schema: CHECK_SCHEMA, text: checkPrompt(spec, angle), png: await encodePNG(onGray(placed)) }, 60_000);
      log.checks = checked.answer;
      spent += checked.dollars;
    } catch (e: any) { log.problem = e.message; }
  } catch (e: any) { log.error = e.message; }
  if (!log.error) writeFileSync(`out/${id}.json`, JSON.stringify(log, null, 1)); // a failed call can be run again
  console.log(JSON.stringify(log));
}
const jobs = Object.keys(CARS).flatMap((n) => [45, 0].flatMap((a) => MAKERS.map((m) => () => one(n, a, m))));
await Promise.all([1, 2, 3, 4, 5, 6].map(async () => { for (let j; (j = jobs.shift());) await j(); }));
console.log(`about $${spent.toFixed(2)} this run`);
