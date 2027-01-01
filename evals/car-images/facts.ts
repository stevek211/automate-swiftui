// Asks text models what each car looks like, the way the app would have to. Text only, well under a cent a car.
//   node --experimental-transform-types --env-file=../receipt-tests/service.env facts.ts <model> [<model>...]
import { mkdirSync, writeFileSync } from "node:fs";
import { ask } from "./text-models.ts";
import { CARS2 } from "./cars-2.ts";

const SCHEMA = {
  type: "object", required: ["rgb", "front", "side", "unsure"],
  properties: {
    rgb: { type: "array", items: { type: "integer" } },
    front: { type: "array", items: { type: "string" } },
    side: { type: "array", items: { type: "string" } },
    unsure: { type: "array", items: { type: "string" } },
  },
};
const question = (s: any) => `An illustrator who has never seen this car will draw it from your notes. Describe how it left the factory in the US, for exactly this year and trim: ${[s.year, s.make, s.model, s.trim, s.cab, s.body_style].filter(Boolean).join(" ")}, painted ${s.color_name}.

- front: 3 to 6 short notes on what is seen from straight ahead: grille shape, pattern and finish; headlight shape and the shape of any daytime running light; front bumper, lower openings and fog lights; badge and where it sits; mirror cap color. Say body color, black or chrome for every part you name.
- side: 1 to 4 short notes on what is seen from the front corner but not from straight ahead: the standard wheels of this trim (number of spokes, finish), door handles, window trim, roof rails, cladding, fender badges.
- rgb: the paint as it looks in even daylight, as [red, green, blue].

First recall which generation and facelift this model year belongs to, and what sets this trim apart from cheaper and pricier ones. Put in front and side only what you are sure of: a wrong note does more harm than a missing one. Leave out optional equipment. Anything you considered but are not sure of goes in unsure instead, with the reason.`;

mkdirSync("out/facts", { recursive: true });
await Promise.all(process.argv.slice(2).flatMap((model) => Object.entries(CARS2).map(async ([name, spec]) => {
  try {
    const { answer, dollars } = await ask(model, question(spec), SCHEMA);
    writeFileSync(`out/facts/${name}-${model}.json`, JSON.stringify({ ...answer, dollars }, null, 1));
  } catch (e: any) { console.log(name, model, e.message); }
})));
