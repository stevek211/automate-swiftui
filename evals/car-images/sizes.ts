// Asks a model for each car's height and width, the way the app would. Writes out/round-4/sizes.json.
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { ask } from "./text-models.ts";
import { CARS4 } from "./cars-4.ts";
import { CARS5 } from "./cars-5.ts";
const ROUND = process.env.ROUND ?? "4", CARS = ROUND === "5" ? CARS5 : CARS4; // ROUND=5 for the words-only cars
const SETS = JSON.parse(readFileSync("../../.claude/worktrees/openai-car-images/supabase/car-photos/cars.json", "utf8"));
mkdirSync(`out/round-${ROUND}`, { recursive: true });
const n = { type: "number" }, sizes: Record<string, any> = {};
await Promise.all(CARS.map(async ([id]) => {
  const c = SETS.find((s: any) => s.id === id);
  const { answer, dollars } = await ask("gemini-helium", `US-market ${c.year} ${c.make} ${c.models[0]} ${c.trims[0] ?? ""} ${c.cab ?? ""} ${c.body}: overall height, and overall width without the mirrors, in inches, from the maker's published specifications.`,
    { type: "object", required: ["height", "width"], properties: { height: n, width: n } }, [], "low");
  sizes[id] = { ...answer, dollars };
}));
writeFileSync(`out/round-${ROUND}/sizes.json`, JSON.stringify(sizes, null, 1));
for (const [id] of CARS) console.log(id.padEnd(42), sizes[id].height, sizes[id].width, (sizes[id].height / sizes[id].width).toFixed(3));
console.log("cost $" + Object.values(sizes).reduce((s, x) => s + x.dollars, 0).toFixed(3));
