#!/bin/sh
# Checks that Sentry emails you: sends one made-up problem as development, then as production.
# Expected: no email for the first, one for the second. Run it once per project, with that project's DSN:
#   evals/alert-tests/send-test.sh 'https://key@host/project'
# To check that a problem coming back emails again: resolve "Test alert, ignore" in Sentry, then
#   evals/alert-tests/send-test.sh 'https://key@host/project' production
set -e
dsn="$1"; scheme="${dsn%%://*}"; rest="${dsn#*://}"; key="${rest%%@*}"; rest="${rest#*@}"; host="${rest%%/*}"; project="${rest#*/}"
case "$dsn" in http*://*@*/?*) ;; *) sed -n '2,6p' "$0"; exit 1;; esac
send() {
  id=$(openssl rand -hex 16)
  printf '{"event_id":"%s"}\n{"type":"event"}\n{"event_id":"%s","message":"Test alert, ignore","level":"error","platform":"other","environment":"%s","fingerprint":["test-alert"]}\n' "$id" "$id" "$1" |
    curl -fsS -o /dev/null "$scheme://$host/api/$project/envelope/" -H "X-Sentry-Auth: Sentry sentry_version=7, sentry_key=$key, sentry_client=test/1" \
      -H 'Content-Type: application/x-sentry-envelope' --data-binary @-
  echo "Sent as $1."
}
if [ -n "$2" ]; then send "$2"; exit; fi
send development
echo "Waiting a minute, so you can see that it doesn't email."; sleep "${WAIT:-60}"
send production
echo "An email should arrive within a few minutes."
