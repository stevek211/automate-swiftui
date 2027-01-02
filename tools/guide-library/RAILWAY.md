# Running the car lookup program on Railway

This runs against the **dev** database. Uploads go straight from the Mac, so nothing needs to be on GitHub.

## Your part
1. Create an account at railway.com and choose the Hobby plan ($5 a month).
2. In Railway, set a spending limit for the account, so it can't bill more than you expect.
3. Tell Claude it's ready. Claude installs Railway's command-line tool, and you sign in when the browser opens.
4. Once the empty service exists, open it in Railway, go to **Variables** and add these. Never paste them in chat.

| Name | Where to find it |
|---|---|
| `PERPLEXITY_API_KEY` | Perplexity's website. Make a new key just for this, so it can be cancelled on its own |
| `SERVICE_TOKEN` | `service.env` in this folder |
| `SUPABASE_URL` | `service.env` |
| `SUPABASE_PUBLIC_KEY` | `service.env` |
| `DAILY_LIMIT_DOLLARS` | `5`, or less |
| `RAILWAY_DEPLOYMENT_DRAINING_SECONDS` | `20` (gives the program time to hand back an unfinished car) |
| `SENTRY_DSN` | Optional: emails you when lookups fail, pause or stop. See `docs/alerts.md` |

Seal the first two with the menu beside each one, so nobody can read them back.

## Claude's part
1. Done: project `automate-lookups`, service `car-lookups`. To upload a new version, run `deploy-railway.command`.
2. Keep it in a **U.S. region** (Railway first chose Amsterdam), one copy only, no public web address.
3. The log should say `Ready. Left to spend today: ...`.
4. Done 2026-12-24: five cars looked up on Railway for $1.48 gave the same mileages as on the Mac, and 32 brands' sites allowed downloads.

## Good to know
- Only one place needs to run it: once Railway works, stop using `start-lookups.command`. If both run, they share the cars and the daily limit.
- The day's spending is kept in the database, so restarts don't reset the limit. A day ends at midnight in New York.
- To stop all spending, remove the deployment in Railway, or cancel the Perplexity key.
- Before pointing it at prod: apply the migrations there, make a new `SERVICE_TOKEN`, and don't allow requests without signing in.

## Switching it from dev to prod

Run `prod-setup.command` four times: `database` (paste into prod's SQL editor), then `url`, `key` and `token` (paste into car-lookups > Variables, then deploy all three together). After that Railway fills prod only; to look up new cars in dev, run `start-lookups.command` on the Mac. Each database keeps its own daily limit.

Done 2026-12-24: Railway now fills prod.
