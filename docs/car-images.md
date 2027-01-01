# Car pictures

Status (2026-12-26): on `main`, and deployed to **dev** and **production**, with the Garage illustrations (section 11). Both have
every photo set of the library (section 10) in the database. Dev may use every license. Production may use only public domain
photos, and only those are uploaded there: the 2023 Accord EX and the 2024 Impreza. Four real pictures were made with the
same code run on a Mac: 2020 M2 CS, 2025 Camry LE, 2018 F-150 XLT, 2019 Civic Sport hatchback. All had the right body, generation
and factory paint. Small badges and wheel-center logos are slightly garbled up close. Prices are from OpenAI's site.

**Since 2026-12-31, Gemini makes the pictures and OpenAI is the fallback (section 12).** This is on dev only, and starts there once
`GEMINI_API_KEY` is set. Sections 3 to 5 and the costs in 10 and 11 describe OpenAI's pictures.

## 1. What was there

- The app showed another company's stock pictures directly, by year, make, model, body style and color:
  no backend, no saved copies, trim ignored.
- Those pictures came from a free demo and carried a large watermark.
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
- Every car ends up at most 90% of the width with its lowest tire on the same line. Code does this, not the prompt, so it always holds.
- Every studio photo should have a soft ground shadow, which is part of the picture: the app adds none. `hasShadow` (`png.ts`) counts dark,
  partly see-through pixels low in the picture. Without a shadow the picture is made once more (error `no ground shadow`), and the
  first one is used if the second goes wrong or isn't allowed yet. Garage illustrations aren't checked for this.
- The phone keeps each picture and asks once a day whether there is a better one. A dropped connection doesn't end the
  wait, and a passing failure is tried again after 5 minutes. Reasons are in the device log, category `CarImage`.
- Two pictures per car, in two styles: 45 (studio photo, front three-quarter, nose left) on Home and the car's page, and 0
  (flat illustration from straight ahead, section 11) in Garage. The app no longer uses 90 (driver's side). They are made at the same time, but separately, so small details can differ: the test M2 CS got
  gold wheels in one and gray in the other.
- The key is `2020_bmw_m2_cs_coupe_c1d_45_us_v1`. I added the body style, because a Civic sedan and hatchback would
  otherwise share a picture, and a pickup's cab for the same reason (it comes from the VIN). Without a verified paint code, the color's name takes its place.

| Part | Where |
|---|---|
| Function, prompt, checks, tests | `supabase/functions/car-image/` |
| Tables, limits, off switch | `supabase/migrations/20261225090000_car_images.sql` and `20261225100000_car_image_two_angles.sql` |
| App | `CarImageStore.swift`, `CarPhoto.swift` |

## 3. Model

`gpt-image-2.6-sunburst`, quality `high`, 1536x768, transparent PNG. OpenAI names the 2.6 models as the replacement for
older ones and as supporting transparent backgrounds. `gpt-image-2` is shut down on 2027-02-10. Sunburst is described as
the detailed one and Flare as the fast one; they cost the same. Set `CAR_IMAGE_MODEL` or `CAR_IMAGE_QUALITY` to compare.
`gpt-6-luna` identifies the car and checks the picture, for well under a cent.

## 4. Cost

Real pictures cost just under $0.03 each, plus about $0.0005 to identify the car and check the picture. With two per car, the
table uses **6.4 cents a car**, rounded up. The second column assumes one picture in five needs a second try, which is a guess.

| Unique cars | All right first time | 1 in 5 remade |
|---|---|---|
| 100 | $6.40 | $7.70 |
| 1,000 | $64 | $77 |
| 10,000 | $640 | $770 |
| 100,000 | $6,400 | $7,700 |

A unique car is one year + make + model + trim + body + color. People with the same car share it. OpenAI's Batch prices
are half, if you ever want to make popular cars ahead of time. Storage and downloads (about 0.5 MB a picture, once per phone)
are extra.

## 5. Waiting time

The test pictures took 22 to 26 seconds each, plus about 6 for the lookup and checks. OpenAI says complex prompts can take up to
2 minutes. Someone with an already-pictured car waits only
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

## 9. Risks

| Risk | What helps | What's left |
|---|---|---|
| Wrong wheels, badges or facelift | Generation, the model years with the same front end, and a pickup's cab are in the prompt; doubts flagged | The main risk. In a test of 15 Toyotas, a 2025 Corolla got the pre-2023 grille in most tries whatever the wording, and the checking model passed one. Reference photos fixed it, for the 55 cars we have photos of (section 10) |
| Checking model misses a fault | Transparency, cropping, size and the shadow are checked by code | View, doors and generation are a model's opinion |
| Color a bit off | RGB value in the prompt when known | Metallic paint varies with light |
| Runaway cost | $5 a day, 12 new pictures (6 cars) per person per day, 2 tries each, off switch | Set a budget in OpenAI too |
| Supabase stops a slow job | Taken over after 5 minutes, up to 2 tries | The free plan's time limit is close to OpenAI's 2 minutes |
| Trademarks | None in code | Ask a lawyer about showing generated pictures of branded cars |

## 10. Photo library

For 55 cars (one version of each of the 50 best sellers, plus five more), two photos of the real car go to OpenAI with the prompt, and it copies
the shape from them. Any other car is drawn from the model's memory, as before. Photos help only the car they show; nothing is trained.

- **Matching** (`references.ts`): make, model, body and model years must fit. The same trim is best. Another trim borrows the body and
  front end but not the wheels. Cars marked `only_this_trim` (Elantra N, Tucson XRT, Outback Wilderness...) are never lent to other trims.
- **Years**: `from` and `to` in `cars.json` are the model years that look the same. Claude filled them in from general knowledge, so check them.
- **Cost**: 4 to 5 cents a picture instead of 3, so about 9 cents a car. No slower (21 to 30 seconds in 17 test pictures).
- **Licenses**: `car_image_settings.reference_licenses` says which photos may be used. It starts as public domain (CC0) only, which is
  2 of the 55 cars. Nearly all the rest are CC BY-SA, whose share-alike terms may reach the generated pictures: ask a lawyer before using
  them in production. `car_images.reference_id` records which photos made each picture, so they can be credited or found again.
- **Private**: the photos are in the `car-references` bucket, which the app can't read, and are not in git.
- If a car's photos can't be loaded, the picture is made without them and marked `needs_review`.

Adding a car: put it in `supabase/car-photos/cars.json`, with a photo folder that has a `SOURCE-CREDITS.csv`, then run `prepare.py` with a
**new** migration name. Rows already in the database are skipped, so change those by hand. Upload the photos before allowing their license:

```sh
supabase storage cp -r supabase/car-photos/files/<car> ss:///car-references/ --content-type image/jpeg --experimental
```

This goes to the linked project, so check that it is dev. Run one at a time: two at once reset each other's login, and the project
then refuses logins for a few minutes.

Pictures made before the library stay as they are. `select car_image_remake('<cache_key>')` makes one again, this time with photos.

## 11. Garage illustrations

Angle 0 has its own prompt (`drawingPrompt` in `prompt.ts`): Steve's, plus a stricter description of the flat look. Two finished
pictures, a black Escalade and a white Supra, go along as style examples. Cars in the photo library also get their photos.

- The examples are in `supabase/car-photos/style/` and must also be in the private bucket as `car-references/style/`. Without them
  no Garage picture is made: nothing is paid, and it is tried again after 5 minutes.
- 1024x1024, car 85% of the width, tires on the same line. Tall vans and SUVs come out a little narrower, to fit the card.
- **Cost**: 7 to 9 cents a picture, so a new car costs about 13 cents with the Home picture. Medium quality saved about a cent and lost
  detail. Making one took 32 to 38 seconds.
- Cars without photos can look like a close relative: a BMW M240i came out with a front much like a 3 Series.

## 12. Gemini first, OpenAI as the fallback

`gemini.ts` has the requests, `draw` in `index.ts` the order.

- **First try**: Gemini (`gemini-nano-banana-3`). If it is down, refuses, or takes over 75 seconds, OpenAI makes the picture in the same run.
- **Second try**, after a finished picture was turned down: OpenAI first, then Gemini.
- Without `GEMINI_API_KEY`, OpenAI makes everything, as before. Removing the secret is the way back.
- `car_images.model` says who made each picture. Fallbacks are in the function's log ("trying the other maker").
- **OpenAI is still needed** either way: it works out which car it is and checks the picture. If it is down, a car nobody has added before can't
  be identified, so it gets no picture yet.
- **Garage takes up to four steps**: look up the car's height and width (without them low cars come out as tall as SUVs), draw, look for the cabin showing
  through the windshield, and darken the glass if it does (nearly always). If a helper step fails, the picture is used without it.
- Home shadows are faded out at the picture's edge (`fadeEdges`), because Gemini's can be wider than the picture.
- **Cost**: about 6 cents for Home and 14 for Garage, so 20 cents a new car instead of about 12. The $5 daily limit then covers about 25 new cars.
- **Time**: about 15 seconds for Home and 30 to 60 for Garage.
- **Processing limit**: the server stops a worker after 2 seconds of computing, and Home and Garage often share one. The first version went over (2.3 seconds,
  "CPU Time exceeded" in the log), which left the picture "working" until the 5-minute takeover. So `gemini.ts` hands Gemini's pictures on as they came, and
  each is decoded once: 1.2 seconds for both on dev. Look at `cpu_time_used` in the log's Shutdown lines after changing any of this.
- **Why**: in 35 cars drawn without photos, Gemini's Garage picture was better for most and Home was about even. In 5 cars drawn from photos, OpenAI was as
  good or better. Neither knows the newest redesigns (2026 RAV4, 2026 Outback, 2027 Telluride) without photos.

Pictures already made stay as they are. Raise `image_version` to have every car made again.

## Trying it on dev

Already deployed. Run the Debug build from this branch, sign in and add a car. After changing the function:

```sh
supabase functions deploy car-image --use-api --project-ref zncdbuvgeufqkqbpsqbe
```

Dev also has database changes from the `ask-your-manual` and `online-backup` branches, so `supabase db push` from this branch
alone stops with "Remote migration versions not found". Don't run the `migration repair` it suggests: that marks those changes
as undone. Push from a folder that has all the branches' migrations, or after they are merged.

## Looking after it

```sql
select cache_key, error, checks from car_images where needs_review;              -- look at these
select car_image_remake('2020_bmw_m2_cs_coupe_misano_blue_metallic_45_us_v1');  -- make one again
update car_image_settings set enabled = false;                                   -- stop making new ones
select day, made, hits, 1 - made::numeric / nullif(hits, 0) as from_library, rejected, errors, dollars from car_image_days;
```

Another angle later: describe it in `ANGLES` in `prompt.ts` and add it to `CarAngle` in the app. The key and tables already have it.
