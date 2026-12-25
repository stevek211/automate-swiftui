// Signs in to CarAPI.app with the secrets CARAPI_TOKEN and CARAPI_SECRET.
const BASE = "https://carapi.app/api";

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

/// GETs a CarAPI path ("trims/v2?year=2018"). Throws only if signing in fails.
export async function carApiGet(pathAndQuery: string, signal?: AbortSignal): Promise<Response> {
  const call = async (token: string) =>
    await fetch(`${BASE}/${pathAndQuery}`, {
      headers: { "Authorization": `Bearer ${token}`, "Accept": "application/json" },
      signal,
    });
  const res = await call(await carApiJWT());
  return res.status === 401 ? await call(await carApiJWT(true)) : res; // JWT revoked early
}
