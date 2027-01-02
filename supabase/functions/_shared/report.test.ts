// deno test --allow-env --allow-net --allow-read --allow-sys --node-modules-dir=none supabase/functions/_shared/report.test.ts
import { assert, assertEquals } from "jsr:@std/assert@1";

Deno.test({ name: "problems reach Sentry with nothing personal in them", sanitizeOps: false, sanitizeResources: false, fn: async () => {
  const bodies: string[] = [];
  const server = Deno.serve({ port: 0, hostname: "127.0.0.1", onListen() {} }, async (req) => {
    const body = req.headers.get("content-encoding") === "gzip" ? req.body!.pipeThrough(new DecompressionStream("gzip")) : req.body;
    bodies.push(await new Response(body).text());
    return new Response("{}");
  });
  Deno.env.set("SUPABASE_URL", "https://nlugowdxamlfrfyfygjd.supabase.co");
  Deno.env.set("SENTRY_DSN", `http://key@127.0.0.1:${server.addr.port}/1`);
  const { problem, scrub } = await import("./report.ts");

  problem("account", "Deleting an account failed", { error: new Error("no row for a@b.com 1HGCM82633A004352 3f2504e0-4f89-41d3-9a0c-0305e82c3301"), status: 500 });
  problem("receipts", "The daily limit for reading receipts was reached", { daily: true, level: "warning" });
  await new Promise((done) => setTimeout(done, 800));
  await server.shutdown();

  const events = bodies.flatMap((b) => b.split("\n").filter((l) => l.includes('"message"')).map((l) => JSON.parse(l)));
  assertEquals(events.map((e) => e.message), ["Deleting an account failed", "The daily limit for reading receipts was reached"]);
  assertEquals(events[0].environment, "production");
  assertEquals(events[0].contexts.details.error, "no row for [email] [VIN] [id]");
  assertEquals(events[0].contexts.details.status, "500");
  assertEquals(events[0].fingerprint.length, 2);
  assertEquals(events[1].fingerprint.length, 3);
  assert(!/a@b\.com|1HGCM|3f2504e0/.test(bodies.join()));
  assertEquals(scrub("GET https://x.com/a?vin=1 Bearer abc.def"), "GET https://x.com/a [key]");
  assertEquals(scrub("2018-subaru-outback 12345678901234567"), "2018-subaru-outback 12345678901234567");
} });
