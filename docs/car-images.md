# Car pictures: OpenAI instead of IMAGIN.studio

Status: built on the `openai-car-images` branch. Not deployed anywhere, and no real OpenAI picture has been made yet,
so how accurate the pictures are is still unknown. Prices checked against OpenAI's site on 2026-12-25.

## 1. What was there

- The app built an IMAGIN.studio web address from year, make, model, body style and color, and showed it directly:
  no backend, no saved copies, trim ignored.
- It used IMAGIN's free demo key. Those photos now come back with a large IMAGIN watermark, on `main` as well.
- Already in place and reused: sign-in checks for Edge Functions, CarAPI (factory color names with RGB values, but
  **no paint codes**), VIN lookup for trim and body style, Supabase storage.
- CarAPI's free plan covers 2015-2020 only. Cars outside that get no factory color list.

## 2. How it works

    app -> car-image function -> which car and color is this?   (remembered in car_image_specs)
                              -> is there a picture for it?     (car_images) -> yes: its web address
                              -> no: one caller makes it, everyone else waits for the same one
           make: OpenAI -> check transparency and cropping -> put the car in the standard position
                 -> a second model checks view, color, doors -> save -> ready

- The function replies at once and works on in the background. The app asks again every 4 seconds.
- Every car ends up 90% of the width with its tires on the same line. Code does this, not the prompt, so it always holds.
- The phone keeps each picture and asks once a day whether there is a better one.
- Garage needs the car facing left, so it mirrors the same picture. Lettering on the car is mirrored too, faintly.
- The key is `2020_bmw_m2_cs_coupe_c1d_270_us_v1`. I added the body style, because a Civic sedan and hatchback would
  otherwise share a picture. Without a verified paint code, the color's name takes its place.

| Part | Where |
|---|---|
| Function, prompt, checks, tests | `supabase/functions/car-image/` |
| Tables, limits, off switch | `supabase/migrations/20261225090000_car_images.sql` |
| App | `CarImageStore.swift`, `CarPhoto.swift` |

## 3. Model

`gpt-image-2.6-sunburst`, quality `high`, 1536x768, transparent PNG. OpenAI names the 2.6 models as the replacement for
older ones and as supporting transparent backgrounds. `gpt-image-2` is shut down on 2027-02-10. Sunburst is described as
the detailed one and Flare as the fast one; they cost the same. Set `CAR_IMAGE_MODEL` or `CAR_IMAGE_QUALITY` to compare.
`gpt-6-luna` identifies the car and checks the picture, for well under a cent.

## 4. Cost

One picture is $0.0275, plus about $0.004 for the prompt and checks: **about 3.2 cents**. The second column assumes one in
five needs a second try, which is a guess until real pictures are made.

| Unique pictures | All right first time | 1 in 5 remade |
|---|---|---|
| 100 | $3.20 | $3.80 |
| 1,000 | $32 | $38 |
| 10,000 | $320 | $380 |
| 100,000 | $3,200 | $3,800 |

A unique picture is one year + make + model + trim + body + color. People with the same car share it. OpenAI's Batch prices
are half, if you ever want to make popular cars ahead of time. Storage and downloads (about 0.5 MB each, once per phone)
are extra.

## 5. Waiting time

OpenAI says complex prompts can take up to 2 minutes. Not measured here. Someone with an already-pictured car waits only
for a download. The real times are recorded in `car_images.latency_ms`.

## 6. Paint matching

1. CarAPI has the car's colors: the result must be one of them.
2. It doesn't: the text model's answer is used only if it says it is sure.
3. Otherwise: the plain color, e.g. "Blue".

Paint codes are never asked for or accepted from a model. The database refuses one unless the row is marked `verified`,
which only a person does. When several paints fit, Vehicle Specs offers them as swatches ("Which blue is it?").

## 7. Database and storage

Four tables, one private table and one public bucket, all new. Nothing existing changes. The app's keys can't read or
write the tables. Deleting an account removes that person's usage counts; the pictures hold nothing personal.

## 8. Moving over

1. Deploy to dev (below) and try 20-30 varied cars. Look at each one.
2. Tune the prompt. Raise `image_version` to remake them.
3. Deploy to prod **before** releasing the app. Until then the app shows the car illustration.
4. IMAGIN is already gone from this branch, since its photos are watermarked.

## 9. Risks

| Risk | What helps | What's left |
|---|---|---|
| Wrong wheels, badges or facelift | Generation in the prompt; doubts flagged | The main risk. Rare trims will be approximate |
| Checking model misses a fault | Transparency, cropping and size are checked by code | View, doors and generation are a model's opinion |
| Color a bit off | RGB value in the prompt when known | Metallic paint varies with light |
| Runaway cost | $5 a day, 6 new pictures per person per day, 2 tries each, off switch | Set a budget in OpenAI too |
| Supabase stops a slow job | Taken over after 5 minutes, up to 2 tries | The free plan's time limit is close to OpenAI's 2 minutes |
| Trademarks | None in code | Ask a lawyer about showing generated pictures of branded cars |

## Trying it on dev

Add `OPENAI_API_KEY=...` to `supabase/functions/.env` in this checkout (git ignores it) with the two CarAPI keys.
OpenAI may ask you to verify your organization first.

```sh
supabase link --project-ref zncdbuvgeufqkqbpsqbe
supabase db push --dry-run    # should list only 20261225090000_car_images.sql
supabase db push
supabase secrets set --env-file supabase/functions/.env --project-ref zncdbuvgeufqkqbpsqbe
supabase functions deploy car-image carapi --project-ref zncdbuvgeufqkqbpsqbe
```

Then run the Debug build from this branch, sign in and add a car.

## Looking after it

```sql
select cache_key, error, checks from car_images where needs_review;              -- look at these
select car_image_remake('2020_bmw_m2_cs_coupe_misano_blue_metallic_270_us_v1');  -- make one again
update car_image_settings set enabled = false;                                   -- stop making new ones
select day, made, hits, 1 - made::numeric / nullif(hits, 0) as from_library, rejected, errors, dollars from car_image_days;
```

Another angle later: describe it in `ANGLES` in `prompt.ts` and let the app ask for it. The key and tables already have it.
