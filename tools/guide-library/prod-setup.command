#!/bin/zsh
# Connects the Railway lookup service to prod. Each step only puts something on the clipboard; you paste it yourself.
#   database -> prod's SQL editor     url, key, token -> car-lookups > Variables in Railway
# The token is prod's own, made on this Mac the first time and kept in service.prod.env (private, never committed or uploaded).
set -eu
cd "$(dirname "$0")"
SWIFT="../../claude automate/Services/SupabaseConfig.swift"
prod() { sed -n '/#else/,/#endif/p' "$SWIFT" | sed -nE "s/.*$1.*\"(.*)\".*/\\1/p"; }
[[ "$(prod 'let url')" == "https://nlugowdxamlfrfyfygjd.supabase.co" ]] || { echo "Couldn't find prod's address in SupabaseConfig.swift. Nothing copied."; exit 1; }
if [[ ! -s service.prod.env ]]; then (umask 077; printf 'SERVICE_TOKEN=%s\n' "$(openssl rand -hex 32)" > service.prod.env); fi
TOKEN="$(sed -n 's/^SERVICE_TOKEN=//p' service.prod.env)"
[[ ${#TOKEN} -eq 64 ]] || { echo "service.prod.env looks damaged. Nothing copied."; exit 1; }
case "${1:-}" in
  database)
    HASH="$(printf %s "$TOKEN" | shasum -a 256 | cut -d' ' -f1)"
    { echo "begin;"; echo "delete from private.service_token;"; echo "insert into private.service_token values ('$HASH');"
      cat ../../supabase/prod/copy_saved_cars.sql; echo "commit;"
      echo "select (select count(*) from private.service_token) as passwords, (select count(*) from public.car_schedules) as saved_cars;"; } | pbcopy
    echo "Copied. Paste it into prod's SQL editor and click Run. It should answer: passwords 1, saved_cars 6." ;;
  url)   prod 'let url' | tr -d '\n' | pbcopy; echo "Copied prod's address. Paste it as SUPABASE_URL in Railway." ;;
  key)   prod 'let publicKey' | tr -d '\n' | pbcopy; echo "Copied prod's public key. Paste it as SUPABASE_PUBLIC_KEY in Railway." ;;
  token) printf %s "$TOKEN" | pbcopy; echo "Copied prod's password (not shown). Paste it as SERVICE_TOKEN in Railway, nowhere else." ;;
  *) echo "Use: prod-setup.command database | url | key | token"; exit 1 ;;
esac
