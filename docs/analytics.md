# Analytics

The app tells Amplitude what people do in it. Events are in `Services/AnalyticsEvent.swift`, sending is in `Services/AnalyticsService.swift`.

- **Nothing is recorded from the screen.** Session Replay was removed in January 2027. Don't add it back without a permission screen,
  a sign that it's recording, and hiding names, emails, VINs and documents.
- **Never sent:** names, emails, VINs, odometer readings, prices, shops, files, document titles, or anything typed. Text that looks like an
  email or VIN is taken out in case it gets in.
- **Also sent:** the account's random id, a random id for the install, phone model, iOS version, language, app version, and when the app is
  opened and left. Amplitude is told not to record the IP address, location or Apple's device id.
- **Debug builds send nothing** unless started with `-testAnalytics`. Demo mode sends none of these events.
- **Turning it off:** `isEnabled = false` in `AnalyticsService`. Amplitude then isn't started at all.

**Deleted accounts:** deleting an account doesn't delete its events from Amplitude. The privacy policy promises that within 30 days, so at least
every two weeks find the people with an **Account Deleted** event and delete them in Amplitude by their user id, which is the account's id.

## Events

Events about a car carry its year, make, model and engine.

| | Event | What it says |
|---|---|---|
| Schedules | **Schedule Requested** | `retry` |
| | **Schedule Ready** | `source`, `wait_seconds`, and how many `services` there are: `with_mileage`, `with_time_only`, `dashboard_decides`, `timing_unknown` |
| | **Schedule Not Ready** | `state`: notFound, failed, serviceOff, waitingForTomorrow, ownerLimit |
| | **Schedule Improved** | a saved car got a better schedule |
| | **Service Plan Viewed** | `state` and number of `services` shown |
| | **Schedule Source Opened** | someone opened the guide behind their schedule |
| | **Last Done Answered** | `category`, and the `answer` picked |
| Cars | **Vehicle Added** | `used_vin`, `onboarding`, `vehicle_count` |
| | **Setup Questions Answered** | `answered`, `skipped` |
| | **Vehicle Switched**, **Vehicle Removed** | |
| | **Mileage Updated** | `how`: typed, estimate confirmed, service plan |
| Logging | **Service Logged** | `how`: receipt, manual, service plan; `categories`, `has_receipt`, `has_cost` |
| | **Visit Edited**, **Visit Deleted** | |
| | **Receipt Permission Chosen** | `allowed` to use OpenAI |
| | **Receipt Scan Started**, **Receipt Read**, **Receipt Read Failed** | photo or PDF, read by server or phone, what was `missing` |
| Documents | **Document Added**, **Document Opened**, **Document Deleted** | `category`. Receipts count too |
| Plus | **Paywall Viewed**, **Paywall Answered** | `reason`, `choice`, `plan` |
| Account | **Onboarding Viewed**, **Onboarding Completed** | |
| | **Sign Up Method Selected** | also sent from the Apple and Google buttons on the log in screen |
| | **Email Sign Up Started**, **Email Sign Up Completed**, **Email Sign Up Failed** | `reason` is a code |
| | **Log In Completed**, **Log In Failed**, **Logged Out**, **Account Deleted** | |
| Learn | **Lesson Viewed**, **Lesson Figure Interacted**, **Guide Viewed** | |
| Diagnose | **Warning Light Viewed**, **Noise Diagnosed**, **Wont Start Guide Viewed**, **Wont Start Symptom Selected** | |
| Other | **App Launched**, **Screen Viewed** | `screen` |
| | **Unfinished Feature Tapped** | `feature`: a button that does nothing yet, such as PDF export |
| | **Setting Changed** | `setting`, `value` |
| | **Reminder Permission Answered**, **Reminder Opened** | |

To see whether service intervals come back well, chart **Schedule Requested → Schedule Ready** as a funnel, then **Schedule Not Ready** by `car`.

## App Store privacy answers

Besides what the app and Sentry need, Amplitude adds these. All are linked to the person, none are used for tracking, and the purpose is Analytics:
**Product Interaction**, **Device ID**, **User ID**, and **Other Data Types** (the car). The privacy policy must name Amplitude too.
