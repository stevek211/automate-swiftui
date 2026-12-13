# Supabase Edge Functions

The app never holds third-party API keys. It calls these functions with the signed-in
user's Supabase session, and the functions call the outside APIs.

| Function | What it does | Secrets it needs |
| --- | --- | --- |
| `perplexity` | Forwards the app's chat-completion body to Perplexity and streams the reply back. Only `sonar` and `sonar-pro`. | `PERPLEXITY_API_KEY` |
| `carapi` | Forwards `/carapi/<path>` to CarAPI.app (makes, models, trims, VIN). Logs in to CarAPI and caches the JWT. | `CARAPI_TOKEN`, `CARAPI_SECRET` |
| `delete-account` | Deletes the caller's rows in every user table, then their auth user. | none (uses the built-in service-role key) |

## Deploy

```sh
brew install supabase/tap/supabase
supabase login
supabase link --project-ref nlugowdxamlfrfyfygjd

supabase secrets set PERPLEXITY_API_KEY=... CARAPI_TOKEN=... CARAPI_SECRET=...
supabase functions deploy perplexity
supabase functions deploy carapi
supabase functions deploy delete-account
```

Deploy the functions before shipping an app build that calls them.

## After deploying

- Rotate the Perplexity key and the CarAPI token/secret. The old ones shipped inside
  earlier app builds and can be pulled out of the binary.
- Delete your local `claude automate/Services/Secrets.swift`, `ci_scripts/ci_post_clone.sh`
  (it only writes that file) and the Xcode Cloud environment variables
  `PERPLEXITY_API_KEY`, `CARAPI_TOKEN`, `CARAPI_SECRET`. The Xcode project picks up every
  file in the folder, so a leftover `Secrets.swift` would still be compiled into the app.

## Adding a user table

Add it to `USER_TABLES` in `functions/delete-account/index.ts` so account deletion
removes it too (or give its `user_id` a foreign key to `auth.users` with `on delete cascade`).
