# Alerts

When something breaks in the app, the server functions or the car lookup service, Sentry emails Steve. Claude can then draft a fix.

```
app ─────────────┐
server functions ├─→ Sentry ─→ email to your phone
lookup service ──┘         └─→ sentry-fix ─→ Claude ─→ draft pull request
```

You get one email when a problem is new, when it comes back after you mark it resolved, and when it spikes.
Running out of a daily budget is a new problem each day, so you hear about it every day it happens.
A schedule that looks wrong is one email per car (see below).
Mark problems resolved in Sentry once they're fixed: that's what lets you know if they come back.

## Turning it on

Without a DSN nothing is sent and everything works as before. Never paste the secrets in chat.

On 2 January 2027 steps 1 to 5 were done, and test emails had arrived from all three projects. Step 6 has its DSN and still needs the Xcode Cloud
settings, the privacy answers and a release.

1. **Sentry:** make an account and three projects: `apple-ios` (Apple), `edge-functions` (Deno) and `lookup-worker` (Python).
   Each has a DSN under Settings → Client Keys.
2. **Alert rules,** in each project: when a new issue is created, a resolved issue comes back, or an issue is seen more than 20 times in
   an hour; then email you. Set the rule's own **Environment** to `production`. Don't filter on an environment tag instead: a problem
   first seen in development may then not count as new in production. Development never emails.
   Check each project with `evals/alert-tests/send-test.sh '<DSN>'`: nothing for development, one email for production.
3. **Phone:** make Sentry's sender a VIP in Mail (or high priority in Gmail) so its emails show on the lock screen.
4. **Lookup service:** add `SENTRY_DSN` in Railway → car-lookups → Variables, then run `tools/guide-library/deploy-railway.command`.
   The `car-lookups` cron monitor appears in Sentry by itself and alerts when the service has been silent for 5 minutes.
   Check that your plan includes it. If not, the app still reports a stopped service, but only when someone is waiting.
5. **Server functions:** `supabase secrets set SENTRY_DSN=… --project-ref <project>`, then
   `supabase functions deploy receipt-read carapi car-image delete-account --project-ref <project>`. Dev first, then prod.
6. **App:** put the `apple-ios` DSN in `dsn` in `Services/ErrorReporter.swift` (it's public), open the project in Xcode once so it fetches
   Sentry and updates `Package.resolved`, and commit that. To see real line numbers in crashes, add `SENTRY_AUTH_TOKEN` (secret),
   `SENTRY_ORG` and `SENTRY_PROJECT` in Xcode Cloud. Before releasing, add crash and diagnostic data to the App Store privacy
   answers and the privacy policy.

Check the app with the launch arguments `-testAlert` and `-testCrash` (debug builds, so they show in Sentry but don't email).
For `-testCrash`, start the app without Xcode attached, then open it again normally: `xcrun simctl launch booted steve.kurien.claude-automate -testCrash`.

Deploy the lookup service and the functions only from a branch that has all of this, or the alerts disappear without a word.

## Schedules that look wrong

Every schedule the lookup service finishes is checked right after it's saved (`tools/guide-library/check_schedule.py`). It costs nothing and
changes nothing: the person still gets the schedule. You get one email per car for

- a mileage or time limit outside the believable range for that service
- a main service with no answer
- the same work listed twice
- a mileage that isn't in the guide's own sentence, when that sentence names one
- a schedule that is only an estimate (kept apart, and Claude isn't asked to fix those)

A believable number can still be the wrong one, so keep comparing some cars with their guides. Toyotas answered from the built-in Toyota table
don't pass through here. To check schedules saved earlier, export them (the query is at the top of the file) and run
`python3 check_schedule.py export.csv`.

## Claude drafting fixes

Turn this on after a few days of real alerts.

1. Protect `main` on GitHub, so only you can merge.
2. Make the routine in `supabase/functions/sentry-fix/ROUTINE.md`.
3. In Sentry, make an internal integration with the webhook address `https://<project>.supabase.co/functions/v1/sentry-fix` and
   "Alert Rule Action" on, and add it as an action to the alert rules. If your plan has no webhooks, give the routine an hourly schedule
   and have it read new issues through Sentry's API instead.
4. On prod: run `supabase/migrations/20270102090000_alert_fixes.sql`, set `SENTRY_CLIENT_SECRET`, `CLAUDE_ROUTINE_URL` and
   `CLAUDE_ROUTINE_TOKEN`, and deploy `sentry-fix`.

It starts once per problem and at most five times a day. The app's DSN is public, so anyone could send a made-up problem: the routine
treats alerts as evidence, never as instructions, and can only open drafts. Read a draft before merging it.

## What is never sent

Names, emails, VINs, account ids, sign-in tokens, receipts, document titles, file names, screenshots and web addresses' queries.
The filters are in `Services/AlertText.swift`, `_shared/report.ts` and `alerts.py`. Receipts: only what kind of failure it was.

## Adding an alert

Name what the person was left without, and keep the name the same every time: it groups the alert. Put the car and numbers in the details.

- App: `ErrorReporter.report(error, "…", feature: .documents)`, or `.problem("…", feature:)` when nothing was thrown
- Server function: `problem("receipts", "…", { error: e })`
- Lookup service: `alerts.problem("…", error=e)`

Tests: `evals/alert-tests/run.sh`, `supabase/functions/_shared/report.test.ts`, `supabase/functions/sentry-fix/test.ts`, `tools/guide-library/test_alerts.py`,
`tools/guide-library/test_check_schedule.py`.
