# Edge Functions

Server code the app calls with the signed-in user's session.

| Function | What it does | Secrets |
|---|---|---|
| `delete-account` | Deletes the caller's files, their rows in every table, then their login | none |
| `carapi` | Passes make, model, trim and color lookups to CarAPI.app | `CARAPI_TOKEN`, `CARAPI_SECRET` |
| `car-image` | Finds or makes the shared picture of a car ([how it works](../../docs/car-images.md)) | `OPENAI_API_KEY`, and the two above |

The CarAPI keys are in `supabase/functions/.env` on Steve's Mac (not in git).

## Deploying

Do dev first, then prod **before releasing a build that uses them**. Until `delete-account`
is there, "Delete account" shows an error. Until `carapi` is there, the app uses its built-in car list.

```sh
supabase functions deploy delete-account carapi --project-ref <project>
supabase secrets set --env-file supabase/functions/.env --project-ref <project>
```

Dev is `zncdbuvgeufqkqbpsqbe`, prod is `nlugowdxamlfrfyfygjd`.

Builds before this one contain the CarAPI keys. Once those builds are retired, make new keys
at CarAPI, set them here, and cancel the old ones. The Xcode Cloud variables `CARAPI_TOKEN`
and `CARAPI_SECRET` are no longer used.

## Adding a table or bucket with people's data

Add it to the lists at the top of `delete-account/index.ts`.
On the phone, put the user's id in the file name or at the end of the settings key, and
`AppState.deleteLocalData` removes it.
