// Proxies CarAPI.app lookups so the CarAPI token and secret stay on the server.
// The app calls  /functions/v1/carapi/<carapi path>?<query>, e.g.
//   /functions/v1/carapi/makes/v2?year=2018&limit=1000
//   /functions/v1/carapi/vin/1HGCM82633A004352
// and gets CarAPI's JSON back unchanged.
//
// Secrets: CARAPI_TOKEN, CARAPI_SECRET
import { json, requireUser } from "../_shared/auth.ts";

const BASE = "https://carapi.app/api";
// Only the endpoints the app uses.
const ALLOWED_PATH = /^(makes\/v2|models\/v2|trims\/v2|exterior-colors\/v2|vin\/[A-HJ-NPR-Z0-9]{17})$/i;

// CarAPI JWTs last 7 days. Cached per warm function instance; a cold start logs in again.
let jwt: string | null = null;
let jwtExpiry = 0;

async function carApiJWT(forceRefresh = false): Promise<string> {
  if (!forceRefresh && jwt && Date.now() < jwtExpiry) return jwt;
  const res = await fetch(`${BASE}/auth/login`, {
    method: "POST",
    headers: { "Content-Type": "application/json", "Accept": "text/plain" },
    body: JSON.stringify({
      api_token: Deno.env.get("CARAPI_TOKEN"),
      api_secret: Deno.env.get("CARAPI_SECRET"),
    }),
  });
  if (!res.ok) throw new Error(`CarAPI login failed: ${res.status}`);
  jwt = (await res.text()).trim().replace(/^"|"$/g, "");
  jwtExpiry = Date.now() + 6 * 24 * 60 * 60 * 1000; // refresh a day early
  return jwt;
}

Deno.serve(async (req) => {
  if (req.method !== "GET") return json({ error: "method not allowed" }, 405);

  const user = await requireUser(req);
  if (!user) return json({ error: "unauthorized" }, 401);

  const url = new URL(req.url);
  // Pathname is /carapi/<path> (or /functions/v1/carapi/<path> locally).
  const path = url.pathname.replace(/^.*?\/carapi\/?/, "");
  if (!ALLOWED_PATH.test(path)) return json({ error: "path not allowed" }, 404);

  const target = `${BASE}/${path}${url.search}`;
  const call = async (token: string) =>
    await fetch(target, { headers: { "Authorization": `Bearer ${token}`, "Accept": "application/json" } });

  let token: string;
  try {
    token = await carApiJWT();
  } catch (e) {
    console.error(e);
    return json({ error: "upstream auth failed" }, 502);
  }
  let res = await call(token);
  if (res.status === 401) res = await call(await carApiJWT(true)); // JWT revoked early

  return new Response(res.body, {
    status: res.status,
    headers: { "Content-Type": res.headers.get("Content-Type") ?? "application/json" },
  });
});
