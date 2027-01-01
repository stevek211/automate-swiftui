// deno test --allow-env --allow-read --allow-net --node-modules-dir=none supabase/functions/car-image/test.ts
// Runs the real function against the real migration in an in-memory Postgres. OpenAI, CarAPI, sign-in and storage are
// stand-ins, so this costs nothing and touches no project.
import { assert, assertEquals } from "jsr:@std/assert@1";
import { PGlite } from "npm:@electric-sql/pglite@0.3";
import { garageParts } from "./gemini.ts";
import { CANVAS, decodePNG, encodePNG, fadeEdges, findCar, hasShadow, type Pixels, placeCar, SQUARE } from "./png.ts";
import { imagePrompt, verdict } from "./prompt.ts";
import { pickReference, referencePrompt, type ReferenceSet } from "./references.ts";
import { type Answer, buildSpec, cacheKey, parseRequest, pickColor, type Spec, specKey } from "./spec.ts";

const M2 = { year: 2020, make: "BMW", model: "M2", trim: "CS", bodyStyle: "Coupe", cab: "", color: "Blue" };
const ANSWER: Answer = {
  real_car: true, make: "BMW", model: "M2", trim: "CS", body_style: "Coupe", generation: "F87, LCI facelift", look_from: 2018, look_to: 2020,
  color_family: "Blue", color_match: "Misano Blue Metallic", confident: true, shades: [{ name: "Misano Blue Metallic", hex: "#1F5FA8" }],
};
const GOOD = { right_car: "yes", body_style: "yes", door_count: "yes", color: "yes", view: "yes", whole_car: "yes", undistorted: "yes", note: "" } as const;

/// A solid blue block standing in for a car, on a clear background.
function block(width: number, height: number, left: number, top: number, w: number, h: number): Pixels {
  const data = new Uint8Array(width * height * 4);
  for (let y = top; y < top + h; y++) for (let x = left; x < left + w; x++) data.set([31, 95, 168, 255], (y * width + x) * 4);
  return { width, height, data };
}

/// The same, standing on a soft shadow.
function shaded(p: Pixels): Pixels {
  const car = findCar(p) as { left: number; top: number; width: number; height: number }, data = p.data.slice();
  for (let y = car.top + car.height; y < car.top + car.height + 25; y++) for (let x = car.left + 100; x < car.left + car.width - 100; x++) data[(y * p.width + x) * 4 + 3] = 90;
  return { ...p, data };
}

Deno.test("requests: real names pass, prompts and private fields don't", () => {
  assertEquals(parseRequest({ ...M2, vin: "WBS123", plate: "ABC" }), M2);
  assertEquals(parseRequest({ year: 2024, make: "Volkswagen", model: "ID.4", trim: null, color: "Unknown" }),
    { year: 2024, make: "Volkswagen", model: "ID.4", trim: "", bodyStyle: "", cab: "", color: "" });
  const truck = { ...M2, bodyStyle: "Truck", cab: "Extended Cab" };
  assertEquals([specKey(M2), specKey(truck)], ["2020|bmw|m2|cs|coupe|blue", "2020|bmw|m2|cs|truck|extended_cab|blue"]);
  assertEquals(parseRequest(truck)?.cab, "Extended Cab");
  assertEquals([parseRequest({ ...truck, cab: "a cat" })?.cab, parseRequest({ ...M2, cab: "Crew Cab" })?.cab], ["", ""]);
  for (const bad of [null, {}, { ...M2, year: "2020" }, { ...M2, year: 1900 }, { ...M2, make: "" }, { ...M2, model: "M2\"; draw {a cat}" },
    { ...M2, model: "x".repeat(61) }, { ...M2, color: 7 }]) assertEquals(parseRequest(bad), null);
  assertEquals(specKey(M2), specKey({ ...M2, make: "bmw", color: "blue" }));
});

Deno.test("colors: the factory list wins, unsure answers fall back, typed text never gets through", () => {
  const list = [{ name: "Ice Cap", rgb: [240, 240, 240], trims: ["LE"] }, { name: "Underground", rgb: null, trims: ["LE"] }];
  assertEquals(pickColor("ice cap", list, ANSWER).color_source, "catalog");
  assertEquals(pickColor("White", list, { ...ANSWER, color_family: "White", color_match: "Ice Cap", shades: [] }).color_name, "Ice Cap");
  const invented = pickColor("White", list, { ...ANSWER, color_match: "Blizzard Pearl", shades: [{ name: "Blizzard Pearl", hex: "#fff" }] });
  assertEquals([invented.color_name, invented.color_source, invented.shades], ["White", "generic", []]);
  assertEquals(pickColor("Blue", [], ANSWER), { color_name: "Misano Blue Metallic", color_rgb: [31, 95, 168], color_source: "model",
    shades: [{ name: "Misano Blue Metallic", rgb: [31, 95, 168] }] });
  assertEquals(pickColor("Blue", [], { ...ANSWER, confident: false }).color_name, "Blue");
  assertEquals(pickColor("with flames", [], { ...ANSWER, confident: false, color_family: "Red" }).color_name, "Red");
});

Deno.test("prompt and key", () => {
  const spec: Spec = { real_car: true, year: 2020, make: "BMW", model: "M2", trim: "CS", body_style: "Coupe", generation: "", cab: "", look_from: null, look_to: null,
    color_name: "Misano Blue Metallic", color_rgb: null, paint_code: null, color_source: "model", shades: [] };
  assertEquals(cacheKey(spec, 45, 1), "2020_bmw_m2_cs_coupe_misano_blue_metallic_45_us_v1");
  assertEquals(cacheKey({ ...spec, paint_code: "C1D" }, 90, 1), "2020_bmw_m2_cs_coupe_c1d_90_us_v1");
  assert(!imagePrompt(spec, 45).includes("paint code"));
  assert(imagePrompt(spec, 45).includes("three-quarter") && imagePrompt(spec, 90).includes("side profile"));
  assert(imagePrompt({ ...spec, paint_code: "C1D" }, 45).includes("- Manufacturer paint code: C1D"));
  const truck = { ...spec, body_style: "Truck", cab: "Extended Cab", look_from: 2018, look_to: 2021 };
  assertEquals(cacheKey(truck, 45, 1), "2020_bmw_m2_cs_truck_extended_cab_misano_blue_metallic_45_us_v1");
  assert(imagePrompt(truck, 45).includes("model years 2018 to 2021") && imagePrompt(truck, 45).includes("- Cab: Extended Cab"));
  assert(!/Cab:|model years/.test(imagePrompt(spec, 45)));
  assertEquals(buildSpec(M2, [], ANSWER).look_to, 2020);
  assertEquals(buildSpec(M2, [], { ...ANSWER, look_from: 2014, look_to: 2017 }).look_from, null); // not this car's year
  // Garage's illustration is its own prompt, and the studio photos are untouched by it.
  const drawn = imagePrompt({ ...spec, look_from: 2018, look_to: 2020 }, 0);
  for (const part of ["vector-style", "straight-on front view", "Exterior paint: Misano Blue Metallic", "Trim: CS\n", "model years 2018 to 2020", "STYLE EXAMPLES"]) assert(drawn.includes(part), part);
  assert(!/undefined|false|null/.test(drawn) && !imagePrompt({ ...spec, trim: "" }, 0).includes("Trim:"));
  assert(!/vector|STYLE EXAMPLES/.test(imagePrompt(spec, 45)));
  assertEquals(cacheKey(spec, 0, 1), "2020_bmw_m2_cs_coupe_misano_blue_metallic_0_us_v1");
  assertEquals([verdict(GOOD), verdict({ ...GOOD, right_car: "no" }), verdict({ ...GOOD, view: "no" })], ["pass", "review", "reject"]);
});

Deno.test("reference photos: the right car, year, trim and cab", async () => {
  const cars = JSON.parse(await Deno.readTextFile(new URL("../../car-photos/cars.json", import.meta.url)));
  const sets: ReferenceSet[] = cars.map((c: Record<string, unknown>) => ({ cab: "", only_this_trim: false, extras: "", license: "", ...c,
    body_style: c.body, year_from: c.from, year_to: c.to }));
  const spec = (year: number, make: string, model: string, trim: string, body_style: string, cab = "") => ({ year, make, model, trim, body_style, cab }) as Spec;
  const pick = (...a: Parameters<typeof spec>) => pickReference(spec(...a), sets);
  // Every car in the list finds its own photos, in every year it covers and under every name.
  for (const s of sets) {
    for (const model of s.models) for (const trim of s.trims.length ? s.trims : [""]) for (const year of [s.year_from, s.year_to]) {
      assertEquals(pick(year, s.make.toUpperCase(), model, trim, s.body_style, s.cab)?.set.id, s.id, `${year} ${model} ${trim}`);
    }
  }
  assertEquals(new Set(sets.map((s) => s.id)).size, sets.length);
  // Before and after a facelift are different photos, and a year nobody has photos of gets none.
  assertEquals([2022, 2023].map((y) => pick(y, "Toyota", "Corolla", "LE", "Sedan")?.set.id), ["2021-toyota-corolla-le", "2025-toyota-corolla-le"]);
  assertEquals([pick(2019, "Toyota", "Corolla", "LE", "Sedan"), pick(2025, "Toyota", "Corolla", "SE", "Hatchback"), pick(2025, "BMW", "M2", "", "Coupe")], [null, null, null]);
  // Another trim borrows the body; a trim that looks nothing like the rest is never lent out.
  const other = pick(2025, "Toyota", "Camry Hybrid", "XSE AWD", "Sedan")!;
  assertEquals([other.set.id, other.sameTrim], ["2025-toyota-camry-le", false]);
  assertEquals([pick(2025, "Hyundai", "Elantra", "SEL", "Sedan"), pick(2025, "Hyundai", "Elantra", "N Line", "Sedan"), pick(2025, "Hyundai", "Elantra", "", "Sedan")], [null, null, null]);
  assertEquals(pick(2024, "Honda", "CR-V", "EX-L AWD", "SUV")?.sameTrim, true);

  const text = (...a: Parameters<typeof spec>) => referencePrompt(spec(...a), pick(...a)!, 45);
  assert(text(2025, "Toyota", "Camry", "XSE", "Sedan").includes("different trim"));
  assert(!/different trim|options most|The photos show the/.test(text(2025, "Toyota", "Camry", "LE", "Sedan")));
  assert(text(2025, "Toyota", "Tacoma", "SR", "Truck", "Crew Cab").includes("The photos show the Extended Cab"));
  assert(text(2024, "Ford", "Mustang", "GT", "Coupe").includes("Nite Pony package"));
});

Deno.test("pictures: survive a round trip, and faults are caught", async () => {
  const noise = { width: 37, height: 21, data: crypto.getRandomValues(new Uint8Array(37 * 21 * 4)) };
  assertEquals((await decodePNG(await encodePNG(noise))).data, noise.data);
  assertEquals(findCar(block(1536, 768, 100, 200, 1300, 400)), { left: 100, top: 200, width: 1300, height: 400 });
  const problem = (p: Pixels) => (findCar(p) as { problem?: string }).problem;
  assertEquals(problem(block(1536, 768, 0, 200, 1300, 400)), "the car is cut off at the edge");
  assertEquals(problem(block(1536, 768, 0, 0, 1536, 768)), "the background is not transparent");
  assertEquals(problem(block(1536, 768, 100, 200, 400, 150)), "the car is too small in the picture");
  // From straight ahead a car is nearly as tall as it is wide. That is wrong for the other views.
  const front = block(1024, 1024, 150, 200, 700, 650);
  assertEquals([problem(front), findCar(front, SQUARE.shape)], ["the shape is not a car", { left: 150, top: 200, width: 700, height: 650 }]);
  const tall = findCar(placeCar(front, { left: 150, top: 200, width: 700, height: 650 }, SQUARE), SQUARE.shape) as { top: number; height: number };
  assert(Math.abs(tall.height - SQUARE.carHeight) <= 2 && Math.abs(tall.top + tall.height - SQUARE.ground) <= 2, JSON.stringify(tall));
});

Deno.test("pictures: a missing shadow is noticed", () => {
  const bare = block(1536, 768, 140, 200, 1250, 400), box = { left: 140, top: 200, width: 1250, height: 400 };
  assertEquals([hasShadow(placeCar(bare, box)), hasShadow(placeCar(shaded(bare), box))], [false, true]);
  const s = buildSpec(M2, [], ANSWER);
  assert(imagePrompt(s, 45).includes("ALWAYS include a soft contact shadow"));
  assert(!/No visible floor|Fully transparent alpha background"/.test(imagePrompt(s, 45)));
});

Deno.test("pictures: a shadow wider than the picture fades out, the car doesn't", () => {
  const p = block(1200, 600, 0, 100, 1200, 470);
  for (let y = 570; y < 600; y++) for (let x = 0; x < 1200; x++) p.data[(y * 1200 + x) * 4 + 3] = 90;
  const out = fadeEdges(p), alpha = (x: number, y: number) => out.data[(y * 1200 + x) * 4 + 3];
  assertEquals([alpha(0, 572), alpha(1199, 572), alpha(600, 599), alpha(600, 572), alpha(0, 300)], [0, 0, 0, 90, 255]);
});

Deno.test("Gemini's Garage request: real proportions, and a low car isn't shown the tall example", () => {
  const s = buildSpec(M2, [], ANSWER), style = [new Blob(["tall"]), new Blob(["low"])];
  const images = (parts: ReturnType<typeof garageParts>) => parts.flatMap((p) => "image" in p ? [p.image] : []);
  const text = (parts: ReturnType<typeof garageParts>) => parts.map((p) => "text" in p ? p.text : "").join("\n");
  const low = garageParts(s, style, null, { height: 55, width: 73 }), tall = garageParts(s, style, null, { height: 70, width: 77 });
  assertEquals([images(low), images(tall), images(garageParts(s, style, null, null))], [[style[1]], style, style]);
  assert(text(low).includes("0.75 times as tall") && text(low).includes("low, wide car") && !text(tall).includes("low, wide car"));
  assert(text(low).includes("Misano Blue Metallic (approximately RGB 31, 95, 168)") && !text(garageParts(s, style, null, null)).includes("inches"));
});

Deno.test("the whole function", async (t) => {
  const db = new PGlite();
  // The parts of Supabase the migration expects.
  await db.exec(`create role anon; create role authenticated; create role service_role;
    create schema auth; create table auth.users (id uuid primary key);
    create schema storage; create table storage.buckets (id text primary key, name text, public boolean, file_size_limit bigint, allowed_mime_types text[]);
    alter default privileges in schema public grant all on tables to anon, authenticated;
    alter default privileges in schema public grant execute on functions to anon, authenticated;`);
  for (const file of ["20261225090000_car_images", "20261225100000_car_image_two_angles", "20261225120000_car_image_cab_and_look",
    "20261226090000_car_references", "20261226100000_car_photos"]) {
    await db.exec(await Deno.readTextFile(new URL(`../../migrations/${file}.sql`, import.meta.url)));
  }
  const people = [crypto.randomUUID(), crypto.randomUUID()];
  for (const p of people) await db.query("insert into auth.users values ($1)", [p]);

  let images = 0, storageDown = false, prompts: string[] = [], sent: number[] = [], photosDown = false, picture = shaded(block(1536, 768, 140, 200, 1250, 400));
  let checks: Record<string, string> = { ...GOOD }, imageStatus = 200, answer: Answer = ANSWER;
  let gemini: "good" | "busy" | "empty" | "lost" = "good", geminiImages = 0, seeThrough = false;
  const files = new Map<string, Uint8Array>();
  let background: Promise<unknown>[] = [];
  Object.assign(globalThis, { EdgeRuntime: { waitUntil: (p: Promise<unknown>) => background.push(p) } });
  const reply = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

  globalThis.fetch = async (input: string | URL | globalThis.Request, init?: RequestInit) => {
    const req = new Request(input, init), url = new URL(req.url), path = url.pathname;
    if (url.host === "carapi.app") return path.endsWith("login") ? new Response("jwt") : reply({ data: [] });
    if (url.host === "api.openai.com") {
      const form = path.endsWith("edits") ? await req.formData() : null;
      const body = form ? Object.fromEntries(form) : await req.json();
      if (form || path.endsWith("generations")) {
        images++;
        prompts.push(body.prompt);
        sent.push(form?.getAll("image[]").length ?? 0);
        assertEquals([body.background, body.size, String(body.n)], ["transparent", body.prompt.includes("STYLE EXAMPLES") ? "1024x1024" : "1536x768", "1"]);
        if (imageStatus !== 200) return reply({ error: { code: "x", message: "no" } }, imageStatus);
        const png = await encodePNG(picture);
        let binary = "";
        for (const b of png) binary += String.fromCharCode(b);
        return reply({ data: [{ b64_json: btoa(binary) }], usage: { input_tokens: 600 + (form ? 1500 : 0), output_tokens: 916, input_tokens_details: { image_tokens: form ? 1500 : 0 } } });
      }
      const out = body.text.format.name === "car" ? answer : checks;
      return reply({ output: [{ content: [{ type: "output_text", text: JSON.stringify(out) }] }], usage: { input_tokens: 1000, output_tokens: 200 } });
    }
    if (url.host === "generativelanguage.googleapis.com") {
      const body = await req.json();
      if (path.endsWith("generateContent")) {
        const asked = Object.keys(body.generationConfig.responseSchema.properties), out = asked.includes("visible") ? { visible: seeThrough } : { height: 55, width: 73 };
        return reply({ candidates: [{ content: { parts: [{ text: JSON.stringify(out) }] } }], usageMetadata: { promptTokenCount: 100, candidatesTokenCount: 10 } });
      }
      geminiImages++;
      if (gemini === "busy") return reply({ error: { message: "busy" } }, 503);
      if (gemini === "lost") throw new TypeError("connection reset");
      if (gemini === "empty") return reply({ steps: [], usage: { total_input_tokens: 1000, total_output_tokens: 0 } });
      let binary = "";
      for (const b of await encodePNG(picture)) binary += String.fromCharCode(b);
      return reply({ steps: [{ type: "model_output", content: [{ type: "image", data: btoa(binary) }] }], usage: { total_input_tokens: 1000, total_output_tokens: 1680 } });
    }
    if (path === "/auth/v1/user") {
      const id = people[Number(req.headers.get("Authorization")!.slice(-1))];
      return id ? reply({ id, aud: "authenticated" }) : reply({ code: "bad_jwt" }, 401);
    }
    if (path.startsWith("/storage/v1/object/") && req.method === "GET") {
      return photosDown ? reply({ message: "Object not found" }, 400) : new Response(new Uint8Array([255, 216]), { headers: { "Content-Type": "image/jpeg" } });
    }
    if (path.startsWith("/storage/v1/object/")) {
      if (storageDown) throw new TypeError("connection reset");
      files.set(path.split("/car-images/")[1], new Uint8Array(await req.arrayBuffer()));
      return reply({ Key: path, Id: "1" });
    }
    if (path.startsWith("/rest/v1/rpc/")) {
      const args = await req.json(), names = Object.keys(args);
      const { rows } = await db.query<{ r: unknown }>(
        `select public.${path.split("/").pop()}(${names.map((n, i) => `${n} => $${i + 1}`).join(", ")}) as r`, Object.values(args));
      return reply(rows[0].r ?? null);
    }
    const table = path.split("/").pop()!;
    if (req.method === "POST") {
      const row = await req.json(), names = Object.keys(row);
      await db.query(`insert into public.${table} (${names}) values (${names.map((_, i) => `$${i + 1}`)}) on conflict do nothing`,
        names.map((n) => n === "shades" ? JSON.stringify(row[n]) : row[n]));
      return new Response(null, { status: 201 });
    }
    const values: unknown[] = [], tests: string[] = [];
    for (const [column, filter] of url.searchParams) {
      const [, op, value] = /^(eq|ilike|in)\.(.*)$/.exec(filter) ?? [];
      if (!op) continue; // select and order
      values.push(op === "in" ? value.slice(1, -1).split(",").map((v) => v.replace(/^"|"$/g, "")) : value);
      tests.push(op === "in" ? `${column} = any($${values.length})` : `${column} ${op === "eq" ? "=" : "ilike"} $${values.length}`);
    }
    const where = tests.length ? ` where ${tests.join(" and ")}` : "";
    if (req.method === "PATCH") {
      const [[column, value]] = Object.entries(await req.json());
      await db.query(`update public.${table} set ${column} = $${values.length + 1}${where}`, [...values, value]);
      return new Response(null, { status: 204 });
    }
    const { rows } = await db.query(`select * from public.${table}${where}`, values);
    return req.headers.get("Accept")?.includes("vnd.pgrst.object") && rows.length === 1 ? reply(rows[0]) : reply(rows);
  };

  for (const [k, v] of Object.entries({ SUPABASE_URL: "http://supabase.test", SUPABASE_ANON_KEY: "a", SUPABASE_SERVICE_ROLE_KEY: "s", OPENAI_API_KEY: "test" })) Deno.env.set(k, v);
  let handler!: (r: Request) => Promise<Response>;
  Deno.serve = ((h: typeof handler) => (handler = h, {})) as unknown as typeof Deno.serve;
  await import("./index.ts");

  const get = async (car: object, person = 0, angle: unknown = 45) => {
    const res = await handler(new Request("http://x/car-image", { method: "POST", body: JSON.stringify({ ...car, angle }), headers: { Authorization: `Bearer t${person}` } }));
    return { code: res.status, ...await res.json() };
  };
  const settle = async () => { while (background.length) await Promise.all(background.splice(0)); };
  const one = async (sql: string) => (await db.query<Record<string, unknown>>(sql)).rows[0];
  const quiet = console.error;
  console.error = () => {};

  await t.step("only signed-in people, only cars", async () => {
    assertEquals((await get(M2, 9)).code, 401);
    assertEquals((await get({ ...M2, model: "{}" })).code, 400);
    answer = { ...ANSWER, real_car: false };
    assertEquals((await get({ ...M2, model: "a cat in a hat" })).reason, "not_a_car");
    answer = ANSWER;
    assertEquals(images, 0);
  });
  await t.step("ten people at once pay for one picture, then everyone shares it", async () => {
    const all = await Promise.all(Array.from({ length: 10 }, (_, i) => get(M2, i % 2)));
    assertEquals(new Set(all.map((r) => r.status)), new Set(["working"]));
    await settle();
    const a = await get(M2), b = await get({ ...M2, make: "bmw" }, 1);
    assertEquals([a.status, a.url, images], ["ready", b.url, 1]);
    assertEquals(a.shades[0].name, "Misano Blue Metallic");
    assert(prompts[0].includes("Exterior color: Misano Blue Metallic (approximately RGB 31, 95, 168)"));
    const saved = await decodePNG([...files.values()][0]);
    const car = findCar(saved) as { left: number; top: number; width: number; height: number };
    assertEquals([saved.width, saved.height], [CANVAS.width, CANVAS.height]);
    assert(Math.abs(car.width - CANVAS.carWidth) <= 2 && Math.abs(car.top + car.height - CANVAS.ground) <= 2, JSON.stringify(car));
  });
  await t.step("the other angle is its own picture, and only known angles are made", async () => {
    const before = images;
    await get(M2, 0, 90); await settle();
    const front = await get(M2), side = await get(M2, 0, 90);
    assertEquals([front.status, side.status, images - before], ["ready", "ready", 1]);
    assert(front.url !== side.url);
    for (const bad of [270, "45", null, "constructor"]) assertEquals((await get(M2, 0, bad)).code, 400);
  });
  await t.step("the money adds up", async () => {
    const day = await one("select * from car_image_days"), made = await one("select * from car_images where status = 'ready'");
    assert(Math.abs(Number(made.dollars) - (600 * 5 + 916 * 30 + 1000 * 0.1 + 200 * 0.5) / 1e6) < 1e-9, String(made.dollars));
    assertEquals([day.made, Number(day.dollars) < 0.07], [2, true]);
  });
  await t.step("a wrong picture is tried twice, then given up on", async () => {
    const before = images, car = { ...M2, year: 2019 };
    checks = { ...GOOD, view: "no" };
    await get(car); await settle(); await get(car); await settle();
    assertEquals([(await get(car)).reason, images - before], ["failed", 2]);
    checks = { ...GOOD };
    await db.query("select car_image_remake(cache_key) from car_images where status = 'failed'");
    await get(car); await settle();
    assertEquals((await get(car)).status, "ready");
  });
  await t.step("a cropped picture is rejected without asking the checking model", async () => {
    const good = picture;
    picture = block(1536, 768, 0, 200, 1536, 400);
    await get({ ...M2, year: 2018 }); await settle();
    assertEquals((await one("select error from car_images where cache_key like '2018%'")).error, "the car is cut off at the edge");
    picture = good;
  });
  await t.step("a picture without its shadow is made once more, and never lost", async () => {
    await db.exec("update car_image_settings set images_per_person = 50");
    const good = picture, bare = block(1536, 768, 140, 200, 1250, 400);
    const row = (year: number) => one(`select * from car_images where cache_key like '${year}%'`);
    const twice = async (year: number, between: () => unknown) => {
      const before = images, car = { ...M2, year };
      picture = bare;
      await get(car); await settle();
      const first = await row(year);
      assertEquals([first.status, first.error], ["queued", "no ground shadow"]);
      await between();
      await get(car); await settle();
      const last = await get(car);
      picture = good; checks = { ...GOOD }; imageStatus = 200;
      return { first, last, made: images - before, now: await row(year) };
    };
    let r = await twice(2001, () => picture = good); // the second has one
    assertEquals([r.last.status, r.made, r.now.needs_review, r.now.error, r.now.path !== r.first.path], ["ready", 2, false, null, true]);
    r = await twice(2002, () => {}); // neither has one: used, for a person to look at
    assertEquals([r.last.status, r.made, r.now.needs_review, r.now.error, r.now.path !== r.first.path], ["ready", 2, true, "no ground shadow", true]);
    for (const [year, spoil] of [[2003, () => checks = { ...GOOD, view: "no" }], [2004, () => imageStatus = 429], [2005, () => imageStatus = 400]] as const) {
      r = await twice(year, spoil); // the second is worse or never comes: the first is used
      assertEquals([r.last.status, r.now.path, r.now.needs_review], ["ready", r.first.path, true]);
      assert(String(r.now.error).startsWith("no ground shadow, and the next try failed"), String(r.now.error));
    }
    r = await twice(2006, () => db.exec("update car_image_settings set enabled = false")); // no second try allowed yet
    assertEquals([r.last.status, r.last.url.endsWith(String(r.first.path)), r.made, r.now.status], ["ready", true, 1, "queued"]);
    await db.exec("update car_image_settings set enabled = true");
  });
  await t.step("an outage costs nothing, uses up no try, and waits five minutes", async () => {
    const before = images, car = { ...M2, year: 2017 };
    imageStatus = 429;
    await get(car); await settle();
    assertEquals([(await get(car)).reason, images - before], ["retry_soon", 1]);
    const row = await one("select attempts, dollars from car_images where cache_key like '2017%'");
    assertEquals([row.attempts, Number(row.dollars)], [0, 0]);
    imageStatus = 200;
  });
  await t.step("a picture that couldn't be saved is never called ready", async () => {
    const car = { ...M2, year: 2015 };
    storageDown = true;
    await get(car, 1); await settle();
    const row = await one("select status, path, error from car_images where cache_key like '2015%'");
    assertEquals([row.status, row.path], ["queued", null]);
    assert(String(row.error).startsWith("saving the picture"), String(row.error));
    storageDown = false;
  });
  await t.step("limits and the off switch stop new pictures, not saved ones", async () => {
    const before = images;
    await db.exec("update car_image_settings set images_per_person = 0");
    assertEquals((await get({ ...M2, year: 2016 })).reason, "person_limit");
    await db.exec("update car_image_settings set images_per_person = 6, daily_dollars = 0.01");
    assertEquals((await get({ ...M2, year: 2016 })).reason, "daily_limit");
    await db.exec("update car_image_settings set daily_dollars = 5, enabled = false");
    assertEquals((await get({ ...M2, year: 2016 })).reason, "disabled");
    assertEquals([(await get(M2)).status, images], ["ready", before]);
    await db.exec("update car_image_settings set enabled = true");
  });
  await t.step("a car in the photo library is drawn from its photos, when their license is allowed", async () => {
    await db.exec("update car_image_settings set images_per_person = 50");
    const draw = async (car: object) => { await get(car); await settle(); return one("select * from car_images order by created_at desc, updated_at desc limit 1"); };
    const accord = { year: 2024, make: "Honda", model: "Accord", trim: "EX", bodyStyle: "Sedan", color: "Blue" };
    const camry = { year: 2025, make: "Toyota", model: "Camry", trim: "LE", bodyStyle: "Sedan", color: "Blue" };
    const as = (c: typeof accord) => { answer = { ...ANSWER, make: c.make, model: c.model, trim: c.trim, body_style: "Sedan", look_from: null, look_to: null }; };
    as(accord);
    let row = await draw(accord);
    assertEquals([row.status, row.reference_id, sent.at(-1), row.needs_review], ["ready", "2023-honda-accord-ex", 2, false]);
    assert(prompts.at(-1)!.includes("REFERENCE PHOTOS"));
    assert(Math.abs(Number(row.dollars) - (600 * 5 + 1500 * 8 + 916 * 30 + 1000 * 0.1 + 200 * 0.5) / 1e6) < 1e-9, String(row.dollars));
    // Share-alike photos stay unused until someone allows them.
    as(camry);
    row = await draw(camry);
    assertEquals([row.status, row.reference_id, sent.at(-1), prompts.at(-1)!.includes("REFERENCE")], ["ready", null, 0, false]);
    await db.exec("update car_image_settings set reference_licenses = array['CC0', 'CC BY-SA 4.0']");
    row = await draw({ ...camry, year: 2026 });
    assertEquals([row.reference_id, sent.at(-1)], ["2025-toyota-camry-le", 2]);
    // Missing photos: still a picture, but one for a person to look at.
    photosDown = true;
    as(accord);
    row = await draw({ ...accord, year: 2025 });
    assertEquals([row.status, row.reference_id, row.needs_review, sent.at(-1)], ["ready", null, true, 0]);
    assert(String(row.error).startsWith("made without its photos"), String(row.error));
    // Garage's picture has the two style examples first. Without them there is no picture, nothing is paid, and it's tried again later.
    const before = images, garage = { ...accord, year: 2023 };
    await get(garage, 0, 0); await settle();
    assertEquals([(await get(garage, 0, 0)).reason, images - before], ["retry_soon", 0]);
    row = await one("select * from car_images where angle = 0");
    assertEquals([row.status, row.attempts, Number(row.dollars)], ["queued", 0, 0]);
    photosDown = false;
    picture = block(1024, 1024, 150, 200, 700, 600);
    await db.exec("update car_images set retry_at = null where angle = 0");
    await get(garage, 0, 0); await settle();
    row = await one("select * from car_images where angle = 0");
    assertEquals([row.status, sent.at(-1), row.reference_id, row.needs_review], ["ready", 4, "2023-honda-accord-ex", false]);
    assert(prompts.at(-1)!.includes("The images after the style examples are photos of this exact model"));
    answer = ANSWER;
  });
  await t.step("Gemini makes the picture, and OpenAI does when it can't", async () => {
    Deno.env.set("GEMINI_API_KEY", "test");
    await db.exec("update car_image_settings set images_per_person = 100, lookups_per_person = 100");
    const wide = shaded(block(1536, 768, 140, 200, 1250, 400)), row = (year: number) => one(`select * from car_images where cache_key like '${year}%'`);
    const draw = async (year: number, angle = 45) => {
      const before = [geminiImages, images];
      await get({ ...M2, year }, 0, angle); await settle();
      return { ...await row(year), asked: [geminiImages - before[0], images - before[1]] } as Record<string, unknown>;
    };
    picture = wide;
    const costs = (a: unknown, b: number) => assert(Math.abs(Number(a) - b) < 1e-3, `${a} is not ${b}`);
    let r = await draw(1990);
    assertEquals([r.status, r.model, r.asked], ["ready", "gemini-nano-banana-3", [1, 0]]);
    costs(r.dollars, 0.0521);
    for (const [year, state, dollars] of [[1991, "busy", 0.0307], [1992, "empty", 0.0322], [1993, "lost", 0.1307]] as const) {
      gemini = state;
      r = await draw(year);
      assertEquals([r.status, r.model, r.asked], ["ready", "gpt-image-2.6-sunburst", [1, 1]], state);
      costs(r.dollars, dollars);
    }
    // Both down: free, and no try is used up, even in Garage where a small question was paid for first.
    gemini = "busy"; imageStatus = 429;
    r = await draw(1994);
    assertEquals([r.status, r.attempts, Number(r.dollars), r.asked], ["queued", 0, 0, [1, 1]]);
    r = await draw(1995, 0);
    assertEquals([r.status, r.attempts, r.asked], ["queued", 0, [1, 1]]);
    gemini = "good"; imageStatus = 200;
    // A picture that was turned down goes to the other maker, and back to Gemini if that one is down.
    checks = { ...GOOD, view: "no" };
    await draw(1996); await draw(1997);
    checks = { ...GOOD };
    r = await draw(1996);
    assertEquals([r.status, r.model, r.asked], ["ready", "gpt-image-2.6-sunburst", [0, 1]]);
    imageStatus = 429;
    r = await draw(1997);
    assertEquals([r.status, r.model, r.asked], ["ready", "gemini-nano-banana-3", [1, 1]]);
    imageStatus = 200;
    // Garage: the windshield is darkened only if the cabin shows through.
    picture = block(1024, 1024, 150, 200, 700, 600);
    assertEquals((await draw(1998, 0)).asked, [1, 0]);
    seeThrough = true;
    r = await draw(1999, 0);
    assertEquals([r.status, r.model, r.asked], ["ready", "gemini-nano-banana-3", [2, 0]]);
    Deno.env.delete("GEMINI_API_KEY");
  });
  await t.step("the app's own keys can't reach any of it", async () => {
    for (const role of ["anon", "authenticated"]) {
      for (const sql of ["select * from car_images", "select * from car_image_settings", "select * from car_reference_sets", "select * from car_reference_photos", "select car_image_remake('x')", "select car_image_settle(0, -5)"]) {
        await db.exec(`set role ${role}`);
        const denied = await db.query(sql).then(() => false, (e) => /permission denied/.test(e.message));
        await db.exec("reset role");
        assert(denied, `${role}: ${sql}`);
      }
    }
  });
  console.error = quiet;
  await db.close();
});
