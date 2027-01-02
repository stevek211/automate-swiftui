// Reads the paperwork from one visit to a shop.
//
//   POST /functions/v1/receipt-read   a form with 1 to 6 "page" files, JPEG, all from the same visit
//   -> {status: "read", answer}             the shape is in prompt.json, and ReceiptAnswer in the app
//      {status: "unavailable", reason}      read it on the phone instead
//
// Receipts show names, addresses and VINs, so nothing from them is kept here: not the pictures, not the answer,
// and nothing in the logs. OpenAI is told not to store them either.
// Limits and the off switch are in the receipt_read_settings table. Secret: OPENAI_API_KEY.
import { adminClient, json, requireUser } from "../_shared/auth.ts";
import { ask, hasKey, OpenAIError } from "../_shared/openai.ts";
import { problem } from "../_shared/report.ts";
import prompt from "./prompt.json" with { type: "json" };

// The setup that evals/receipt-tests/compare chose. Test there before changing it.
const MODEL = Deno.env.get("RECEIPT_MODEL") ?? "gpt-6-luna";
/// Dollars per million tokens, checked 2026-12-29. Update this if you change the model.
const PRICE = { in: 0.10, out: 0.50 };

const MAX_PAGES = 6;
const MAX_PAGE_BYTES = 4_000_000;
const MAX_BYTES = 15_000_000;
/// More than a read should cost. Set aside first, then corrected to the real cost.
const reserve = (pages: number) => (pages * 12_000 * PRICE.in + 4_000 * PRICE.out) / 1e6;

class TooBig extends Error {}

/// Stops reading as soon as it's too big, whatever the request says about its own size.
async function limited(req: Request): Promise<Uint8Array<ArrayBuffer>> {
  const parts: Uint8Array[] = [];
  let size = 0;
  for await (const part of req.body ?? []) {
    size += part.length;
    if (size > MAX_BYTES) throw new TooBig();
    parts.push(part);
  }
  const all = new Uint8Array(size);
  let at = 0;
  for (const part of parts) { all.set(part, at); at += part.length; }
  return all;
}

/// The pages in order, or why they can't be used.
async function pagesIn(req: Request): Promise<Uint8Array[] | string> {
  const body = await limited(req);
  const form = await new Response(body, { headers: { "Content-Type": req.headers.get("Content-Type") ?? "" } }).formData().catch(() => null);
  const files = form?.getAll("page") ?? [];
  if (!files.length) return "no pages";
  if (files.length > MAX_PAGES) return "too many pages";
  const pages: Uint8Array[] = [];
  for (const file of files) {
    if (!(file instanceof File)) return "not a JPEG";
    if (file.size > MAX_PAGE_BYTES) throw new TooBig();
    const page = new Uint8Array(await file.arrayBuffer());
    if (page[0] !== 0xff || page[1] !== 0xd8 || page[2] !== 0xff) return "not a JPEG";
    pages.push(page);
  }
  return pages;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "method not allowed" }, 405);
  try {
    const user = await requireUser(req);
    if (!user) return json({ error: "unauthorized" }, 401);
    const pages = await pagesIn(req);
    if (typeof pages === "string") return json({ error: pages }, 400);
    if (!hasKey()) problem("receipts", "The OpenAI key for reading receipts is missing");
    if (!hasKey()) return json({ status: "unavailable", reason: "disabled" });

    const admin = adminClient(), reserved = reserve(pages.length);
    const { data: allowed, error } = await admin.rpc("receipt_read_reserve", { p_user: user.id, p_dollars: reserved });
    if (error) throw new Error(`receipt_read_reserve: ${error.message}`);
    // "disabled" is our own switch, and a person's limit is theirs alone. This one stops everybody.
    if (allowed === "daily_limit") problem("receipts", "The daily budget for reading receipts ran out", { daily: true, where_to_raise_it: "receipt_read_settings.daily_dollars" });
    if (allowed !== "ok") return json({ status: "unavailable", reason: allowed });

    let answer: unknown = null, spent = reserved;
    try {
      const reply = await ask({
        model: MODEL, price: PRICE, name: prompt.name, schema: prompt.schema, instructions: prompt.instructions.join("\n"), text: prompt.text,
        pictures: pages.map((bytes) => ({ type: "image/jpeg", bytes })), detail: "original", effort: "low", maxTokens: 4000,
      }, 30_000);
      answer = reply.answer;
      spent = reply.dollars;
    } catch (e) {
      // Only what kind of failure it was: OpenAI's own words could repeat what's on the receipt.
      const kind = e instanceof OpenAIError ? e.kind : "failed";
      console.error("reading a receipt:", kind);
      problem("receipts", `OpenAI couldn't read a receipt: ${kind}`, { pages: pages.length });
      if (e instanceof OpenAIError) spent = e.free ? 0 : e.dollars || reserved;
    }
    const { error: unsettled } = await admin.rpc("receipt_read_settle", { p_reserved: reserved, p_actual: spent, p_failed: !answer });
    if (unsettled) { // the reservation stands, so it's only ever overcounted
      console.error("receipt_read_settle:", unsettled.message);
      problem("receipts", "The cost of reading a receipt wasn't saved", { level: "warning", code: unsettled.code });
    }
    return answer ? json({ status: "read", answer }) : json({ status: "unavailable", reason: "failed" });
  } catch (e) {
    if (e instanceof TooBig) return json({ error: "too big" }, 413);
    console.error("receipt-read failed:", e instanceof Error ? e.message : "unknown");
    problem("receipts", "The receipt reader stopped with an error", { kind: e instanceof Error ? e.name : "unknown" });
    return json({ error: "could not read the receipt" }, 500);
  }
});
