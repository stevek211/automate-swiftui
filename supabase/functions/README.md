# Edge Functions

Server code the app calls with the signed-in user's session.

| Function | What it does | Secrets |
|---|---|---|
| `delete-account` | Deletes the caller's files, their rows in every table, then their login | none |
| `carapi` | Passes make, model, trim and color lookups to CarAPI.app | `CARAPI_TOKEN`, `CARAPI_SECRET` |
| `car-image` | Finds or makes the shared picture of a car ([how it works](../../docs/car-images.md)) | `GEMINI_API_KEY`, `OPENAI_API_KEY`, and the two above |
| `receipt-read` | Has OpenAI read the pages of a shop receipt. Keeps nothing from them | `OPENAI_API_KEY` |
| `sentry-fix` | Asks Claude to draft a fix for a new problem ([how alerts work](../../docs/alerts.md)) | `SENTRY_CLIENT_SECRET`, `CLAUDE_ROUTINE_URL`, `CLAUDE_ROUTINE_TOKEN` |

All of them report problems to Sentry when `SENTRY_DSN` is set.

The CarAPI keys are in `supabase/functions/.env` on Steve's Mac (not in git).

## Deploying

Do dev first, then prod **before releasing a build that uses them**. Until `delete-account`
is there, "Delete account" shows an error. Until `carapi` is there, the app uses its built-in car list.

```sh
supabase functions deploy delete-account carapi --project-ref <project>
supabase secrets set --env-file supabase/functions/.env --project-ref <project>
```

Dev is `zncdbuvgeufqkqbpsqbe`, prod is `nlugowdxamlfrfyfygjd`.
The first three are on both since 2026-12-26, and `receipt-read` since 2026-12-29, switched on.

`receipt-read` needs the tables in `migrations/20261229130000_receipt_reads.sql`, and does nothing until it's switched on (`false` turns it off again, for the next receipt):

```sql
update receipt_read_settings set enabled = true;
```

The limits (20 receipts a day each, $5 a day in all) are in the same table. While it's off or over a limit,
the app reads receipts on the phone. Before changing `prompt.json` or the model, test with `evals/receipt-tests/compare/run.sh`.

Don't run a plain `supabase db push` on prod: the four `20261224` migrations are for dev only (prod got the same things from
`supabase/prod/`), so it would fail on them. Push from a copy of the folder without those four.

Builds before this one contain the CarAPI keys. Once those builds are retired, make new keys
at CarAPI, set them here, and cancel the old ones. The Xcode Cloud variables `CARAPI_TOKEN`
and `CARAPI_SECRET` are no longer used.

## Adding a table or bucket with people's data

Add it to the lists at the top of `delete-account/index.ts`.
On the phone, put the user's id in the file name or at the end of the settings key, and
`AppState.deleteLocalData` removes it.
