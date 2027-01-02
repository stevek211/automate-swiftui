// Finds, or makes, the shared picture of a kind of car.
//
//   POST /functions/v1/car-image   {year, make, model, trim, bodyStyle, color, angle}   angle: 0, 45 or 90, see prompt.ts
//   -> {status: "ready", url, shades}     show it
//      {status: "working", shades}        being made; ask again in a few seconds
//      {status: "unavailable", reason}    use the fallback picture
//
// Making one takes up to two minutes, so it carries on after the reply is sent. The next request finds it.
// Limits and the off switch are in the car_image_settings table.
//
// Gemini makes the picture, and OpenAI does if Gemini can't. OpenAI also works out which car it is and checks the picture.
//
// Secrets: OPENAI_API_KEY, GEMINI_API_KEY, and CARAPI_TOKEN and CARAPI_SECRET for the factory color lists.
import { adminClient, json, requireUser } from "../_shared/auth.ts";
import { carApiGet } from "../_shared/carapi.ts";
import { problem } from "../_shared/report.ts";
import { GEMINI_IMAGE_MODEL, hasGemini, makeGeminiImage } from "./gemini.ts";
import { ask, hasKey, IMAGE_MODEL, LOST_IMAGE, makeImage, OpenAIError, RESERVE } from "./openai.ts";
import { ANGLES, CHECK_SCHEMA, checkPrompt, type Checks, imagePrompt, verdict } from "./prompt.ts";
import { pickReference, type Reference, referencePrompt, type ReferenceSet } from "./references.ts";
import { decodePNG, encodePNG, fadeEdges, findCar, hasShadow, onGray, placeCar } from "./png.ts";
import {
  type Answer, ANSWER_INSTRUCTIONS, ANSWER_SCHEMA, buildSpec, cacheKey, type CatalogColor, catalogColors, parseRequest,
  type Request as CarRequest, type Spec, specKey,
} from "./spec.ts";

declare const EdgeRuntime: { waitUntil(work: Promise<unknown>): void };

const BUCKET = "car-images";
const PHOTOS = "car-references";
/// The error of a picture that is fine apart from its missing shadow. It is made once more, and used if that goes wrong.
const NO_SHADOW = "no ground shadow";
/// Supabase's free plan stops the work after 150 seconds. Gemini usually needs 15 to 60, OpenAI 25 to 40.
const TIME = { gemini: 75_000, all: 130_000 };

type Admin = ReturnType<typeof adminClient>;

/// Calls a database function and throws if it fails.
async function rpc<T>(admin: Admin, name: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await admin.rpc(name, args);
  if (error) throw new Error(`${name}: ${error.message}`);
  return data as T;
}

/// The car's factory colors, or none if CarAPI doesn't have it or doesn't answer.
async function factoryColors(car: CarRequest): Promise<CatalogColor[]> {
  try {
    const query = new URLSearchParams({ make: car.make, model: car.model, year: String(car.year), limit: "1000" });
    const res = await carApiGet(`exterior-colors/v2?${query}`, AbortSignal.timeout(10_000));
    return res.ok ? catalogColors((await res.json()).data ?? [], car.trim) : [];
  } catch (e) {
    console.error("factory colors:", e);
    problem("car pictures", "The factory colors couldn't be fetched", { error: e, level: "warning" });
    return [];
  }
}

const outOfBudget = () => problem("car pictures", "The daily budget for car pictures ran out", { daily: true, where_to_raise_it: "car_image_settings" });

/// Which car and color this is: remembered from last time, or worked out once. A string says why not.
async function resolve(admin: Admin, car: CarRequest, userId: string): Promise<Spec | string> {
  const key = specKey(car);
  const { data: known, error } = await admin.from("car_image_specs").select().eq("spec_key", key).maybeSingle();
  if (error) throw new Error(`car_image_specs: ${error.message}`);
  if (known) return known as Spec;
  if (!hasKey()) problem("car pictures", "The OpenAI key for car pictures is missing");
  if (!hasKey()) return "disabled";

  const allowed = await rpc<string>(admin, "car_image_reserve", { p_user: userId, p_kind: "lookup", p_dollars: RESERVE.lookup });
  if (allowed === "daily_limit") outOfBudget();
  if (allowed !== "ok") return allowed;
  const catalog = await factoryColors(car);
  let spent = RESERVE.lookup;
  try {
    const { answer, dollars } = await ask<Answer>({
      name: "car", schema: ANSWER_SCHEMA, instructions: ANSWER_INSTRUCTIONS,
      text: JSON.stringify({
        year: car.year, make: car.make, model: car.model, trim: car.trim, body_style: car.bodyStyle,
        requested_color: car.color, factory_colors: catalog.map((c) => c.name),
      }),
    });
    spent = dollars;
    const spec = buildSpec(car, catalog, answer);
    // Two people can ask at once: the first answer is kept, so both get the same picture.
    const { error } = await admin.from("car_image_specs").upsert({ spec_key: key, ...spec }, { onConflict: "spec_key", ignoreDuplicates: true });
    if (error) throw new Error(`saving the car: ${error.message}`);
    const { data: saved } = await admin.from("car_image_specs").select().eq("spec_key", key).single();
    return (saved as Spec | null) ?? spec;
  } catch (e) {
    if (!(e instanceof OpenAIError)) throw e;
    if (e.free) spent = 0;
    console.error("identifying the car:", e.message);
    problem("car pictures", "A car couldn't be identified for its picture", { error: e, car: key });
    return "lookup_failed";
  } finally {
    await rpc(admin, "car_image_settle", { p_reserved: RESERVE.lookup, p_actual: spent });
  }
}

const download = (admin: Admin, paths: string[]) => Promise.all(paths.map(async (path) => {
  const { data, error } = await admin.storage.from(PHOTOS).download(path);
  if (error) throw new Error(`${path}: ${error.message}`);
  return data;
}));

/// Photos of this car from the library, if it has any we may use.
async function referencePhotos(admin: Admin, spec: Spec, licenses: string[]): Promise<{ reference: Reference; photos: Blob[] } | null> {
  const { data: sets, error } = await admin.from("car_reference_sets").select().ilike("make", spec.make).in("license", licenses);
  if (error) throw new Error(`car_reference_sets: ${error.message}`);
  const reference = pickReference(spec, sets as ReferenceSet[]);
  if (!reference) return null;
  const { data: rows, error: failed } = await admin.from("car_reference_photos").select("path").eq("set_id", reference.set.id).order("position");
  if (failed) throw new Error(`car_reference_photos: ${failed.message}`);
  if (!rows.length) throw new Error(`${reference.set.id} has no photos`);
  return { reference, photos: await download(admin, rows.map((r) => r.path)) };
}

/// The last try, if only its shadow was missing: good enough to show when there is nothing better.
async function shadowless(admin: Admin, key: string): Promise<string | null> {
  const { data, error } = await admin.from("car_images").select("path, error").eq("cache_key", key).maybeSingle();
  if (error) throw new Error(`car_images: ${error.message}`);
  return data?.error === NO_SHADOW ? data.path : null;
}

/// The picture from the first maker that can make it. Gemini goes first, except on a second try: that follows a picture that
/// was turned down, so the other maker has a go. `spend` is told every cost, also of a maker that failed.
async function draw(
  spec: Spec, angle: number, attempt: number, style: Blob[], found: { reference: Reference; photos: Blob[] } | null, spend: (dollars: number) => void,
): Promise<{ png: Uint8Array; model: string }> {
  const until = Date.now() + TIME.all, left = () => until - Date.now();
  const gemini = async () => ({ png: await makeGeminiImage(spec, angle, style, found, Math.min(TIME.gemini, left()), spend), model: GEMINI_IMAGE_MODEL });
  const openai = async () => {
    const prompt = imagePrompt(spec, angle) + (found ? referencePrompt(spec, found.reference, angle) : "");
    const made = await makeImage(prompt, ANGLES[angle].size, [...style, ...found?.photos ?? []], left());
    spend(made.dollars);
    return { png: made.png, model: IMAGE_MODEL };
  };
  const makers = !hasGemini() ? [openai] : attempt > 1 ? [openai, gemini] : [gemini, openai];
  for (const [i, maker] of makers.entries()) {
    try {
      return await maker();
    } catch (e) {
      if (e instanceof OpenAIError && !e.free) spend(e.dollars || LOST_IMAGE); // assume the worst
      if (i === makers.length - 1 || left() < 20_000) throw e;
      console.error("trying the other maker:", e instanceof Error ? e.message : e);
      problem("car pictures", `${maker === gemini ? "Gemini" : "OpenAI"} couldn't make a picture, so the other one is trying`, { error: e, level: "warning" });
    }
  }
  throw new Error("no maker");
}

/// One paid try at a picture. Always reports back, so the row is never left "working".
async function make(admin: Admin, key: string, spec: Spec, angle: number, attempt: number, licenses: string[]) {
  const began = Date.now();
  const result = {
    outcome: "error" as "ready" | "rejected" | "error",
    path: null as string | null, review: false, checks: null as unknown, error: null as string | null, free: false, dollars: 0,
  };
  const { canvas, examples = [], drawn } = ANGLES[angle];
  let photosFailed: string | null = null, spare: string | null = null, model: string | null = null;
  try {
    if (attempt > 1) spare = await shadowless(admin, key);
    // Without the examples the style would be off, so there is no picture yet and it is tried again later.
    const style = await download(admin, examples);
    // Without its photos a car still gets a picture, marked for a person to look at.
    const found = await referencePhotos(admin, spec, licenses).catch((e) => {
      photosFailed = `made without its photos: ${e instanceof Error ? e.message : e}`;
      return null;
    });
    const image = await draw(spec, angle, attempt, style, found, (dollars) => result.dollars += dollars);
    model = image.model;
    const { error: unsaved } = await admin.from("car_images").update({ reference_id: found?.reference.set.id ?? null }).eq("cache_key", key);
    if (unsaved) console.error(`${key}: saving which photos were used: ${unsaved.message}`);
    let file = image.png;
    result.outcome = "rejected";
    try {
      const pixels = await decodePNG(image.png);
      const car = findCar(pixels, canvas.shape);
      if ("problem" in car) throw new Error(car.problem);
      const placed = drawn ? placeCar(pixels, car, canvas) : fadeEdges(placeCar(pixels, car, canvas));
      file = await encodePNG(placed);
      try {
        const { answer, dollars } = await ask<Checks>({
          name: "checks", schema: CHECK_SCHEMA, text: checkPrompt(spec, angle), png: await encodePNG(onGray(placed)),
        }, 20_000);
        result.dollars += dollars;
        result.checks = answer;
        const decision = verdict(answer);
        result.review = decision !== "pass";
        if (decision !== "reject") result.outcome = "ready";
        else result.error = answer.note || "failed the picture check";
      } catch (e) { // the picture is fine as far as we can tell; let a person look
        result.outcome = "ready";
        result.review = true;
        result.error = `not checked: ${e instanceof Error ? e.message : e}`;
      }
      if (!drawn && result.outcome === "ready" && !hasShadow(placed)) {
        result.review = true;
        result.error = NO_SHADOW;
        if (attempt === 1) result.outcome = "rejected";
      }
    } catch (e) {
      result.error = e instanceof Error ? e.message : String(e);
    }
    // A new name each time: phones and the CDN keep a picture forever.
    const path = `${key}/${Date.now()}.png`;
    const { error } = await admin.storage.from(BUCKET).upload(path, file, { contentType: "image/png", cacheControl: "31536000" });
    if (error) throw new Error(`saving the picture: ${error.message}`);
    result.path = path;
  } catch (e) {
    result.outcome = "error"; // there is no saved file to show, whatever we thought of the picture
    result.error = e instanceof Error ? e.message : String(e);
    result.free = result.dollars < 0.01; // no picture was paid for, at most a small question about the car
  }
  if (spare && result.outcome !== "ready") {
    result.outcome = "ready";
    result.path = spare;
    result.review = true;
    result.error = `${NO_SHADOW}, and the next try failed: ${result.error}`;
  }
  // A try with no shadow keeps that exact error, which shadowless looks for.
  if (photosFailed && !(result.outcome === "rejected" && result.error === NO_SHADOW)) {
    result.review = true;
    result.error = [photosFailed, result.error].filter(Boolean).join("; ");
  }
  if (result.outcome !== "ready") problem("car pictures", "A car picture couldn't be made", { picture: key, attempt, outcome: result.outcome, error: result.error });
  if (result.error) console.error(`${key} try ${attempt}: ${result.outcome}: ${result.error}`);
  await rpc(admin, "car_image_finish", {
    p_key: key, p_attempt: attempt, p_outcome: result.outcome, p_path: result.path, p_review: result.review, p_checks: result.checks,
    p_error: result.error, p_free: result.free, p_reserved: RESERVE.image, p_dollars: result.dollars,
    p_latency: Date.now() - began, p_model: model,
  });
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "method not allowed" }, 405);
  try {
    const user = await requireUser(req);
    if (!user) return json({ error: "unauthorized" }, 401);
    const body = await req.json().catch(() => null);
    const car = parseRequest(body);
    if (!car) return json({ error: "not a car" }, 400);
    const angle = body.angle;
    if (typeof angle !== "number" || !Object.hasOwn(ANGLES, angle)) return json({ error: "no such angle" }, 400);

    const admin = adminClient();
    const spec = await resolve(admin, car, user.id);
    if (typeof spec === "string") return json({ status: "unavailable", reason: spec });
    if (!spec.real_car) return json({ status: "unavailable", reason: "not_a_car" });

    const { data: settings, error } = await admin.from("car_image_settings").select("image_version, reference_licenses").single();
    if (error) throw new Error(`car_image_settings: ${error.message}`);
    const key = cacheKey(spec, angle, settings.image_version);
    const claim = await rpc<{ state: string; path?: string; attempt?: number; reason?: string }>(admin, "car_image_claim", {
      p_key: key, p_spec: spec, p_angle: angle, p_version: settings.image_version, p_user: user.id, p_reserve: RESERVE.image,
    });
    const shades = spec.shades;
    switch (claim.state) {
      case "ready":
        return json({ status: "ready", url: admin.storage.from(BUCKET).getPublicUrl(claim.path!).data.publicUrl, shades });
      case "claimed":
        EdgeRuntime.waitUntil(make(admin, key, spec, angle, claim.attempt!, settings.reference_licenses).catch((e) => {
          console.error(key, e);
          problem("car pictures", "Saving a car picture failed", { error: e, picture: key });
        }));
        return json({ status: "working", shades });
      case "working":
        return json({ status: "working", shades });
      default: {
        if (claim.reason === "daily_limit") outOfBudget();
        // No second try for now (a limit, or switched off): show the one without a shadow meanwhile.
        const path = await shadowless(admin, key);
        if (path) return json({ status: "ready", url: admin.storage.from(BUCKET).getPublicUrl(path).data.publicUrl, shades });
        return json({ status: "unavailable", reason: claim.reason ?? claim.state, shades });
      }
    }
  } catch (e) {
    console.error("car-image failed:", e);
    problem("car pictures", "The car picture function stopped with an error", { error: e });
    return json({ error: "could not get the picture" }, 500);
  }
});
