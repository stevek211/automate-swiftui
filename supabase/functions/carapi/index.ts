// Proxies CarAPI.app lookups so the CarAPI token and secret stay on the server.
// The app calls  /functions/v1/carapi/<carapi path>?<query>, e.g.
//   /functions/v1/carapi/makes/v2?year=2018&limit=1000
//   /functions/v1/carapi/vin/1HGCM82633A004352
// and gets CarAPI's JSON back unchanged.
//
// Secrets: CARAPI_TOKEN, CARAPI_SECRET
import { json, requireUser } from "../_shared/auth.ts";
import { carApiGet } from "../_shared/carapi.ts";
import { problem } from "../_shared/report.ts";

// Only the endpoints the app uses.
const ALLOWED_PATH = /^(makes\/v2|models\/v2|trims\/v2|exterior-colors\/v2|vin\/[A-HJ-NPR-Z0-9]{17})$/i;

Deno.serve(async (req) => {
  if (req.method !== "GET") return json({ error: "method not allowed" }, 405);

  const user = await requireUser(req);
  if (!user) return json({ error: "unauthorized" }, 401);

  const url = new URL(req.url);
  // Pathname is /carapi/<path> (or /functions/v1/carapi/<path> locally).
  const path = url.pathname.replace(/^.*?\/carapi\/?/, "");
  if (!ALLOWED_PATH.test(path)) return json({ error: "path not allowed" }, 404);

  let res: Response;
  try {
    res = await carApiGet(`${path}${url.search}`);
  } catch (e) {
    console.error(e);
    problem("car lists", "CarAPI couldn't be reached or refused our key", { error: e, list: path.split("/")[0] });
    return json({ error: "upstream auth failed" }, 502);
  }

  // The app falls back to its built-in car list, so nobody would notice. Others, like 404, only mean it doesn't know the car.
  if ([401, 402, 403, 429].includes(res.status) || res.status >= 500) {
    problem("car lists", `CarAPI answered ${res.status}`, { list: path.split("/")[0] }); // never the whole path: it can hold a VIN
  }

  return new Response(res.body, {
    status: res.status,
    headers: { "Content-Type": res.headers.get("Content-Type") ?? "application/json" },
  });
});
