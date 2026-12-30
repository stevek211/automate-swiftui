// deno test --allow-env --allow-read --allow-net --node-modules-dir=none supabase/functions/receipt-read/test.ts
// Runs the real function against the real migration in an in-memory Postgres. OpenAI and sign-in are stand-ins,
// so this costs nothing and touches no project.
import { assert, assertEquals } from "jsr:@std/assert@1";
import { PGlite } from "npm:@electric-sql/pglite@0.3";

const SECRET = "Jordan Example, 12 Private Lane"; // on the receipt, so it must never be logged or saved
const ANSWER = { shop: "Harbor Auto Care", date: "2026-11-14", mileage: 45100, services: [{ name: "Oil & filter change", cost: 64, passed: null }], recommended: [SECRET], total: 64 };
const JPEG = new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3]);

Deno.test("the whole function", async (t) => {
  const db = new PGlite();
  // The parts of Supabase the migration expects.
  await db.exec(`create role anon; create role authenticated; create role service_role;
    create schema auth; create table auth.users (id uuid primary key);
    alter default privileges in schema public grant all on tables to anon, authenticated;
    alter default privileges in schema public grant execute on functions to anon, authenticated;`);
  await db.exec(await Deno.readTextFile(new URL("../../migrations/20261229130000_receipt_reads.sql", import.meta.url)));
  const people = Array.from({ length: 4 }, () => crypto.randomUUID());
  for (const p of people) await db.query("insert into auth.users values ($1)", [p]);

  // deno-lint-ignore no-explicit-any
  let asked: any[] = [], status = 200, output = JSON.stringify(ANSWER), offline = false;
  const reply = (body: unknown, code = 200) => new Response(JSON.stringify(body), { status: code, headers: { "Content-Type": "application/json" } });
  globalThis.fetch = async (input: string | URL | globalThis.Request, init?: RequestInit) => {
    const req = new Request(input, init), url = new URL(req.url);
    if (url.host === "api.openai.com") {
      asked.push(await req.json());
      if (offline) throw new TypeError(`connection reset while sending ${SECRET}`);
      if (status !== 200) return reply({ error: { code: "x", message: `can't use this: ${SECRET}` } }, status);
      return reply({ output: [{ type: "reasoning" }, { content: [{ type: "output_text", text: output }] }], usage: { input_tokens: 8000, output_tokens: 400 } });
    }
    if (url.pathname === "/auth/v1/user") {
      const id = people[Number(req.headers.get("Authorization")!.slice(-1))];
      return id ? reply({ id, aud: "authenticated" }) : reply({ code: "bad_jwt" }, 401);
    }
    const args = await req.json(), names = Object.keys(args);
    const { rows } = await db.query<{ r: unknown }>(
      `select public.${url.pathname.split("/").pop()}(${names.map((n, i) => `${n} => $${i + 1}`).join(", ")}) as r`, Object.values(args));
    return reply(rows[0].r ?? null);
  };

  for (const [k, v] of Object.entries({ SUPABASE_URL: "http://supabase.test", SUPABASE_ANON_KEY: "a", SUPABASE_SERVICE_ROLE_KEY: "s", OPENAI_API_KEY: "test" })) Deno.env.set(k, v);
  let handler!: (r: Request) => Promise<Response>;
  Deno.serve = ((h: typeof handler) => (handler = h, {})) as unknown as typeof Deno.serve;
  await import("./index.ts");

  const logged: string[] = [], kept = { error: console.error, log: console.log };
  console.error = console.log = (...parts: unknown[]) => { logged.push(parts.map((p) => p instanceof Error ? `${p.message} ${p.stack}` : String(p)).join(" ")); };
  const send = async (pages: (Uint8Array | string)[], person = 0) => {
    const form = new FormData();
    for (const p of pages) form.append("page", typeof p === "string" ? p : new Blob([p as Uint8Array<ArrayBuffer>], { type: "image/jpeg" }));
    const res = await handler(new Request("http://x/receipt-read", { method: "POST", body: form, headers: { Authorization: `Bearer t${person}` } }));
    return { code: res.status, ...await res.json() };
  };
  const day = async () => (await db.query<{ reads: number; failed: number; dollars: string }>("select * from receipt_read_days")).rows[0];
  const COST = (8000 * 0.10 + 400 * 0.50) / 1e6;

  await t.step("off until someone turns it on", async () => {
    assertEquals(await send([JPEG]), { code: 200, status: "unavailable", reason: "disabled" });
    assertEquals(asked.length, 0);
    await db.exec("update receipt_read_settings set enabled = true");
  });
  await t.step("only signed-in people, only JPEG pages, and not too many or too big", async () => {
    assertEquals((await send([JPEG], 9)).code, 401);
    assertEquals((await handler(new Request("http://x/receipt-read"))).status, 405);
    assertEquals([(await send([])).code, (await send(Array(7).fill(JPEG))).error], [400, "too many pages"]);
    assertEquals([(await send([new Uint8Array([0x89, 0x50, 0x4e])])).error, (await send(["text"])).error], ["not a JPEG", "not a JPEG"]);
    const big = new Uint8Array(4_000_001); big.set(JPEG);
    const three = new Uint8Array(3_000_000); three.set(JPEG);
    assertEquals([(await send([big])).code, (await send(Array(6).fill(three))).code], [413, 413]);
    const wrong = new Request("http://x/receipt-read", { method: "POST", body: "{}", headers: { Authorization: "Bearer t0", "Content-Type": "application/json" } });
    assertEquals((await handler(wrong)).status, 400);
    assertEquals([asked.length, await day()], [0, undefined]);
  });
  await t.step("reads all the pages together, the way it was tested", async () => {
    assertEquals(await send([JPEG, JPEG, JPEG]), { code: 200, status: "read", answer: ANSWER });
    const [q] = asked, content = q.input[0].content;
    assertEquals([q.model, q.store, q.reasoning.effort, q.text.format.strict], ["gpt-6-luna", false, "low", true]);
    assertEquals(content.map((c: { type: string }) => c.type), ["input_text", "input_image", "input_image", "input_image"]);
    assertEquals([content[1].detail, content[1].image_url], ["original", "data:image/jpeg;base64,/9j/4AECAw=="]);
    assert(q.instructions.includes("Never repeat a person's name") && !JSON.stringify(q).includes(people[0]));
    const d = await day();
    assertEquals([d.reads, d.failed], [1, 0]);
    assert(Math.abs(Number(d.dollars) - COST) < 1e-9, d.dollars);
  });
  await t.step("when OpenAI fails the app is told to read it on the phone, and only real costs count", async () => {
    const before = Number((await day()).dollars);
    status = 429;
    assertEquals(await send([JPEG]), { code: 200, status: "unavailable", reason: "failed" });
    assert(Math.abs(Number((await day()).dollars) - before) < 1e-9);
    status = 200; output = `{"shop": "${SECRET}`; // cut off, but paid for
    assertEquals((await send([JPEG])).reason, "failed");
    assert(Math.abs(Number((await day()).dollars) - before - COST) < 1e-9);
    output = JSON.stringify(ANSWER); offline = true; // may have been charged, so the worst is assumed
    assertEquals((await send([JPEG])).reason, "failed");
    assert(Number((await day()).dollars) > before + 2 * COST);
    offline = false;
    assertEquals((await day()).failed, 3);
  });
  await t.step("twenty a day each, even all at once", async () => {
    const all = await Promise.all(Array.from({ length: 25 }, () => send([JPEG], 1)));
    assertEquals([all.filter((r) => r.status === "read").length, all.filter((r) => r.reason === "person_limit").length], [20, 5]);
    assertEquals((await send([JPEG], 2)).status, "read");
    await db.exec("update private.receipt_read_use set day = day - 1");
    assertEquals((await send([JPEG], 1)).status, "read"); // a new day
    assertEquals((await db.query("select * from private.receipt_read_use where user_id = $1", [people[1]])).rows.length, 1);
  });
  await t.step("the daily budget holds for everyone together", async () => {
    await db.exec("update receipt_read_settings set daily_dollars = (select dollars from receipt_read_days) + 0.004");
    const before = asked.length;
    const all = await Promise.all(Array.from({ length: 5 }, () => send([JPEG], 3)));
    assert(all.some((r) => r.reason === "daily_limit") && asked.length - before < 5);
    assert(Number((await day()).dollars) <= Number((await db.query<{ d: string }>("select daily_dollars d from receipt_read_settings")).rows[0].d));
    await db.exec("update receipt_read_settings set daily_dollars = 5");
  });
  await t.step("nothing from a receipt is logged or saved", async () => {
    assert(logged.length >= 3, "the failures above were logged");
    for (const line of logged) assert(!line.includes("Jordan") && !line.includes("Harbor"), line);
    const { rows } = await db.query("select * from receipt_read_days"), used = (await db.query("select * from private.receipt_read_use")).rows;
    assert(!/Jordan|Harbor/.test(JSON.stringify([rows, used])));
  });
  await t.step("deleting an account deletes its count, and the app can't touch any of this", async () => {
    await db.query("delete from auth.users where id = $1", [people[1]]);
    assertEquals((await db.query("select * from private.receipt_read_use where user_id = $1", [people[1]])).rows.length, 0);
    for (const sql of ["select * from receipt_read_settings", "update receipt_read_settings set enabled = true", "select receipt_read_reserve(gen_random_uuid(), 0)", "select receipt_read_settle(0, -5, false)", "select * from private.receipt_read_use"]) {
      await db.exec("set role authenticated");
      const refused = await db.query(sql).then(() => false, (e) => /permission denied/.test(String(e)));
      await db.exec("reset role");
      assert(refused, sql);
    }
  });
  Object.assign(console, kept);
});
