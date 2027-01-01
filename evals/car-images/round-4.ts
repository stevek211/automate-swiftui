// Round four: 15 cars from memory. OpenAI as the app uses it, against Gemini with the height fix. Costs money.
//   node --experimental-transform-types --env-file=../receipt-tests/service.env round-4.ts [part of a name...]
// Gemini's Garage request carries the car's real size (sizes.ts), then: darken the glass if the cabin shows, measure, and draw once more
// if the proportions are off by more than OFF. The closer of the two is kept.
import { existsSync, readFileSync, writeFileSync } from "node:fs";
(globalThis as any).Deno = { env: { get: (k: string) => process.env[k] } };
const fn = "../../supabase/functions/car-image/";
const { ask: askApp, makeImage } = await import(fn + "openai.ts");
const { ANGLES, CHECK_SCHEMA, checkPrompt, imagePrompt } = await import(fn + "prompt.ts");
const { decodePNG, encodePNG, findCar, hasShadow, onGray, placeCar } = await import(fn + "png.ts");
import { ask } from "./text-models.ts";
import { gemini, geminiDollars } from "./gemini-image.ts";
import { fixParts, geminiParts, GLASS } from "./gemini-prompt.ts";
import { CARS4 } from "./cars-4.ts";
import { CARS5 } from "./cars-5.ts";
const ROUND = process.env.ROUND ?? "4", CARS = ROUND === "5" ? CARS5 : CARS4; // ROUND=5: new cars, both views, only the "-words" makers

const OUT = `out/round-${ROUND}`, STYLE = "../../supabase/car-photos/", LIMIT = 6, OFF = 0.06;
const SETS = JSON.parse(readFileSync("../../.claude/worktrees/openai-car-images/supabase/car-photos/cars.json", "utf8"));
const SIZES = JSON.parse(readFileSync(`${OUT}/sizes.json`, "utf8"));
/// The "-words" makers draw Garage from words alone: no style examples, and no line that mentions them.
const cut = (text: string, from: string | RegExp, to: string) => { const after = text.replace(from, to); if (after === text) throw new Error("the prompt changed: " + from); return after; };
function wordsOnly(parts: any[]) {
  const text = parts.filter((p) => p.text && !p.text.startsWith("Style example")).map((p) => p.text).join("\n\n");
  const plain = [[/, and it must look like part of the same set as the (two )?style examples?/, ""], [/Drawing style, exactly as in the style examples?:/, "Drawing style, like flat artwork made in Adobe Illustrator:"], [/ like blacked-out glass in the style examples?/, " like blacked-out glass"]]
    .reduce((t, [from, to]) => cut(t, from, to as string), text);
  if (/style example/i.test(plain)) throw new Error("a style example is still mentioned");
  return [{ text: plain }];
}
let spent = 0;
const wanted = process.argv.slice(2);

/// Height over body width, as in measure.ts.
function shape(p: any): number {
  const rows: [number, number][] = [];
  for (let y = 0; y < p.height; y++) {
    let a = -1, b = -1;
    for (let x = 0; x < p.width; x++) if (p.data[(y * p.width + x) * 4 + 3] > 200) { if (a < 0) a = x; b = x; }
    if (a >= 0) rows.push([y, b - a + 1]);
  }
  const wide = Math.max(...rows.map((r) => r[1]));
  while (rows[0][1] < wide * 0.2) rows.shift(); // an antenna
  const top = rows[0][0], tall = rows.at(-1)![0] - top + 1;
  const lower = rows.filter((r) => r[0] > top + tall * 0.5 && r[0] < top + tall * 0.9).map((r) => r[1]).sort((x, y) => x - y);
  return tall / lower[Math.floor(lower.length * 0.8)];
}
function garageParts(name: string, spec: any, examples: string[]) {
  const { height, width } = SIZES[name], low = height / width < 0.85;
  const parts: any[] = geminiParts(name, spec, 0, low ? examples.slice(1) : examples, [], false), last = parts.at(-1);
  const swap = (from: string, to: string) => { if (!last.text.includes(from)) throw new Error("the prompt changed: " + from); last.text = last.text.replace(from, to); };
  swap("\n\nDrawing style,", `\n\nProportions, which matter as much as the design: the real car is ${height} inches tall and ${width} inches wide without its mirrors. From the ground under the tires to the top of the roof, the drawing is ${(height / width).toFixed(2)} times as tall as the body is wide.${low ? " It is a low, wide car: the windshield is a shallow band and the roof above it is a thin sliver." : ""}\n\nDrawing style,`);
  swap("One thin, flat, solid black shadow lies under the car and tapers to a point just past each tire.", "One very thin, flat, solid black shadow lies on the ground, only a sliver tall, and tapers to a point just past each tire. Between the tires, clear empty background shows between the shadow and the underside of the car.");
  if (low) { parts[0].text = parts[0].text.replace("the two style examples", "the style example"); last.text = last.text.replaceAll("the style examples", "the style example"); }
  return parts;
}
async function one(name: string, paint: string, angle: number, maker: string) {
  const id = `${name}-${angle}-${maker}`;
  if (existsSync(`${OUT}/${id}.json`) || (wanted.length && !wanted.some((w) => id.includes(w)))) return;
  if (spent > LIMIT) return console.log(id, "skipped: spending limit");
  const words = maker.endsWith("-words"), openai = maker.startsWith("openai");
  const set = SETS.find((s: any) => s.id === name), { size, canvas, drawn, examples = [] } = ANGLES[angle], real = SIZES[name].height / SIZES[name].width;
  const spec: any = { real_car: true, year: set.year, make: set.make, model: set.models[0], trim: set.trims[0] ?? "", body_style: set.body, color_name: paint,
    cab: set.cab ?? "", generation: "", look_from: set.from, look_to: set.to, color_rgb: null, paint_code: null, color_source: "model", shades: [] };
  const style = examples.map((e: string) => STYLE + e), log: any = { id, name, angle, maker, dollars: 0 }, began = Date.now();
  const pay = (d: number) => { log.dollars += d; spent += d; };
  const place = async (png: Uint8Array) => {
    const pixels = await decodePNG(png), box = findCar(pixels, canvas.shape);
    if ("problem" in box) throw new Error(box.problem);
    return placeCar(pixels, box, canvas);
  };
  const garage = async (n: number) => {
    const file = (x: string) => `${OUT}/${id}-try${n}${x}.png`;
    const parts = garageParts(name, spec, style);
    let made = await gemini(words ? wordsOnly(parts) : parts, size); pay(geminiDollars(made.usage));
    writeFileSync(file(""), made.png);
    let placed = await place(made.png);
    writeFileSync(file("-gray"), await encodePNG(onGray(placed)));
    const seen = await ask("gemini-helium", "This is a flat illustration of a car from the front. Its windshield should be nearly solid dark charcoal, with two diagonal bands and two faint front headrests at most. Is a lighter rear window opening, a cabin mirror or a steering wheel visible through the windshield?",
      { type: "object", required: ["visible"], properties: { visible: { type: "boolean" } } }, [file("-gray")], "low");
    pay(seen.dollars);
    if (seen.answer.visible) {
      made = await gemini(fixParts("", file(""), GLASS), size); pay(geminiDollars(made.usage));
      placed = await place(made.png); log.glass = (log.glass ?? 0) + 1;
    }
    return { placed, shape: shape(placed) };
  };
  try {
    let placed: any;
    if (openai || angle !== 0) {
      const asked = imagePrompt(spec, angle), prompt = words && drawn ? cut(asked, /\n+STYLE EXAMPLES\n[\s\S]*$/, "") : asked;
      if (openai) {
        const made = await makeImage(prompt, size, (words ? [] : style).map((f: string) => new Blob([readFileSync(f)], { type: "image/jpeg" })));
        pay(made.dollars); placed = await place(made.png);
      } else {
        const made = await gemini([{ text: prompt }], size); pay(geminiDollars(made.usage)); placed = await place(made.png);
      }
    } else {
      const off = (x: { shape: number }) => Math.abs(x.shape / real - 1);
      let best = await garage(1); log.tries = [best.shape];
      if (off(best) > OFF) { const again = await garage(2); log.tries.push(again.shape); if (off(again) < off(best)) best = again; }
      placed = best.placed;
    }
    log.seconds = Math.round((Date.now() - began) / 1000);
    if (drawn) { log.real = real; log.shape = shape(placed); } else log.shadow = hasShadow(placed);
    writeFileSync(`${OUT}/${id}.png`, await encodePNG(placed));
    const picture = await encodePNG(onGray(placed)), check = () => askApp({ name: "checks", schema: CHECK_SCHEMA, text: checkPrompt(spec, angle), png: picture }, 60_000);
    const checked = await check().catch(check); // a dropped connection
    log.checks = checked.answer; log.checking = checked.dollars; spent += checked.dollars;
  } catch (e: any) { log.problem = e.message; }
  if (existsSync(`${OUT}/${id}.png`)) writeFileSync(`${OUT}/${id}.json`, JSON.stringify(log, null, 1)); // a failed picture can be run again
  const bad = Object.entries(log.checks ?? {}).filter(([, v]) => v === "no" || v === "unsure").map(([k, v]) => `${k}:${v}`).join();
  console.log(id, log.seconds + "s", (log.dollars * 100).toFixed(1) + "c", drawn && log.shape ? `shape ${log.shape.toFixed(2)} real ${real.toFixed(2)}` : "", log.tries?.length > 1 ? "REDRAWN from " + log.tries[0].toFixed(2) : "", log.glass ? "glass x" + log.glass : "", log.shadow === false ? "NO SHADOW" : "", log.problem ?? "", bad, bad ? log.checks.note : "");
}
const queue = (m: string) => CARS.flatMap(([n, p]) => (m.endsWith("-words") && ROUND === "4" ? [0] : [0, 45]).map((a) => () => one(n, p, a, m)));
await Promise.all((ROUND === "5" ? ["openai-words", "gemini-words"] : ["openai", "gemini", "openai-words", "gemini-words"]).flatMap((m) => { const jobs = queue(m); return Array.from({ length: 15 }, async () => { for (let j; (j = jobs.shift());) await j(); }); }));
console.log(`about $${spent.toFixed(2)} this run`);
