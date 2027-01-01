// Round two: the whole thing with nobody helping. facts.ts wrote what each car looks like; this makes the pictures,
// has a model compare each with those facts, and corrects the ones with a clear fault. Costs money.
//   node --experimental-transform-types --env-file=../receipt-tests/service.env round-2.ts make|check|fix [part of a name...]
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
(globalThis as any).Deno = { env: { get: (k: string) => process.env[k] } };
const fn = "../../supabase/functions/car-image/";
const { ask: askApp } = await import(fn + "openai.ts");
const { ANGLES, CHECK_SCHEMA, checkPrompt, imagePrompt } = await import(fn + "prompt.ts");
const { decodePNG, encodePNG, findCar, hasShadow, onGray, placeCar } = await import(fn + "png.ts");
import { ask } from "./text-models.ts";
import { gemini, geminiDollars } from "./gemini-image.ts";
import { geminiParts } from "./gemini-prompt.ts";
import { CARS2 } from "./cars-2.ts";

const MODEL = "gemini-4-carbon", OUT = "out/round-2", STYLE = "../../supabase/car-photos/";
mkdirSync(OUT, { recursive: true });
const [step, ...wanted] = process.argv.slice(2);
const read = (f: string) => JSON.parse(readFileSync(f, "utf8"));
const save = (f: string, x: unknown) => writeFileSync(f, JSON.stringify(x, null, 1));
const lines = (l: string[]) => l.map((x) => `- ${x}`).join("\n");

/// Places the picture as the app does and runs the app's own check on it.
async function finish(id: string, png: Uint8Array, spec: any, angle: number, log: any) {
  writeFileSync(`${OUT}/${id}-raw.png`, png);
  try {
    const pixels = await decodePNG(png), { canvas, drawn } = ANGLES[angle];
    const box = findCar(pixels, canvas.shape);
    if ("problem" in box) throw new Error(box.problem);
    const placed = placeCar(pixels, box, canvas);
    writeFileSync(`${OUT}/${id}.png`, await encodePNG(placed));
    writeFileSync(`${OUT}/${id}-gray.png`, await encodePNG(onGray(placed)));
    if (!drawn) log.shadow = hasShadow(placed);
    log.checks = (await askApp({ name: "checks", schema: CHECK_SCHEMA, text: checkPrompt(spec, angle), png: await encodePNG(onGray(placed)) }, 60_000)).answer;
  } catch (e: any) { log.problem = e.message; }
  save(`${OUT}/${id}.json`, log);
}

const FAULTS = {
  type: "object", required: ["faults"],
  properties: { faults: { type: "array", items: {
    type: "object", required: ["part", "seen", "should_be", "sure", "matters"],
    properties: { part: { type: "string" }, seen: { type: "string" }, should_be: { type: "string" }, sure: { type: "boolean" }, matters: { type: "boolean" } },
  } } },
};
async function findFaults(id: string, spec: any, facts: any, angle: number) {
  const drawn = ANGLES[angle].drawn;
  const { answer, dollars } = await ask(MODEL, `The ${drawn ? "first " : ""}picture should show a ${[spec.year, spec.make, spec.model, spec.trim, spec.cab, spec.body_style].filter(Boolean).join(" ")} in ${spec.color_name}. Find real faults in it, for someone who will correct them.

What the car should have:
${lines(drawn ? facts.front : [...facts.front, ...facts.side])}
${drawn ? `
It is a flat illustration on purpose, seen from straight ahead. The second picture is another car in the same set, for the drawing style only. In that style the windshield is nearly solid dark charcoal with two diagonal bands and two faint headrests; a light rear window, cabin mirror or steering wheel showing through it is a fault that matters. Shading is flat, with no soft gradients. Simplified detail is not a fault.` : `
It is a studio photo. Tire lettering, a license plate and parts that no factory car of this kind has are faults.`}

For each fault: part, what is seen, and what it should be instead, precise enough to redraw it.
- sure: true only if the picture plainly contradicts the list above, or is plainly broken. A part that is hidden, too small to tell or merely not mentioned is not a fault. Antennas, sensors, tow hooks and bumper openings are real parts, not faults.
- matters: true only if an owner would notice it on a phone: a wrong grille, headlights, bumper, wheels, color, badge, proportions, or the windshield fault above.
An empty list is the right answer for a good picture.`, FAULTS, [`${OUT}/${id}-gray.png`, ...(drawn ? [`${STYLE}style/garage-2.jpg`] : [])], "low");
  return { faults: answer.faults, dollars };
}
const serious = (faults: any[]) => faults.filter((f) => f.sure && f.matters);

async function one(name: string, angle: number) {
  const id = `${name}-${angle}`;
  if (wanted.length && !wanted.some((w) => id.includes(w))) return;
  const facts = read(`out/facts/${name}-${MODEL}.json`), spec = { ...CARS2[name], color_rgb: facts.rgb }, { size, examples = [] } = ANGLES[angle];
  const began = Date.now(), seconds = () => Math.round((Date.now() - began) / 1000);
  try {
    if (step === "make" && !existsSync(`${OUT}/${id}.json`)) {
      const parts = angle === 0
        ? geminiParts(name, spec, 0, examples.map((e: string) => STYLE + e), [], true, { rgb: facts.rgb, facts: facts.front })
        : [{ text: `${imagePrompt(spec, angle)}\n\nTHIS EXACT CAR HAS\n${lines([...facts.front, ...facts.side, "Only the standard equipment of this trim, and plain tires without lettering"])}` }];
      const made = await gemini(parts, size);
      await finish(id, made.png, spec, angle, { id, seconds: seconds(), dollars: geminiDollars(made.usage) });
      console.log("made", id, seconds());
    }
    if (step === "check" && !existsSync(`${OUT}/${id}.faults.json`)) {
      const found = await findFaults(id, spec, facts, angle);
      save(`${OUT}/${id}.faults.json`, { ...found, seconds: seconds() });
      console.log(`${id} ${seconds()}s ${(found.dollars * 100).toFixed(1)}c`, found.faults.map((f: any) => `\n   ${f.sure && f.matters ? "FIX " : "skip"} ${f.part}: ${f.seen} -> ${f.should_be}`).join("") || "fine");
    }
    if (step === "fix" && !existsSync(`${OUT}/${id}-fix.json`)) {
      const { faults } = read(`${OUT}/${id}.faults.json`), todo = serious(faults);
      if (!todo.length) return;
      const made = await gemini([
        { text: `Correct this finished ${ANGLES[angle].drawn ? "illustration" : "studio photo"}:` }, { image: `${OUT}/${id}-raw.png` },
        { text: `Change only these parts:\n${lines(todo.map((f: any) => `${f.part}: it should be ${f.should_be}`))}\n\nKeep every other part exactly the same: the car's position and size, outlines, shading, colors, badges, lights, shadow and transparent background.` },
      ], size);
      const log: any = { id, seconds: seconds(), dollars: geminiDollars(made.usage) };
      await finish(`${id}-fix`, made.png, spec, angle, log);
      const after = log.problem ? { faults, dollars: 0 } : await findFaults(`${id}-fix`, spec, facts, angle);
      log.before = todo.length; log.after = serious(after.faults).length; log.left = after.faults; log.recheck = after.dollars;
      log.used = !log.problem && log.after < log.before; // otherwise the first picture stays
      save(`${OUT}/${id}-fix.json`, log);
      console.log("fixed", id, `${log.before} -> ${log.after}`, log.used ? "used" : "NOT used", log.problem ?? "");
    }
  } catch (e: any) { console.log(id, "FAILED", e.message); }
}
const jobs = Object.keys(CARS2).flatMap((n) => [45, 0].map((a) => () => one(n, a)));
await Promise.all(Array.from({ length: 10 }, async () => { for (let j; (j = jobs.shift());) await j(); }));
