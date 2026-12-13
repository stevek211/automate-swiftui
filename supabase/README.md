# Supabase

The app keeps the signed-in user's data on the phone (JSON files) and mirrors
every change to Supabase through `Services/CloudSync.swift`.

## Tables

| Table | Holds | From |
|---|---|---|
| `vehicles` | cars | `Vehicle` |
| `service_logs` | logged services and "AutoGuard Baseline" estimates (`is_baseline`) | `ServiceLog` |
| `maintenance_items` | upcoming / overdue items | `MaintenanceItem` |
| `vehicle_documents` | receipts, insurance, registration; file in Storage bucket `vehicle-documents` at `<user id>/<file name>` | `VehicleDocument` |
| `vehicle_oem_schedules` | manufacturer schedule and its sources, as JSON, one row per car | `OEMScheduleItemInput`, `OEMScheduleSource` |

Every table has `user_id`, `created_at`, `updated_at` and `deleted_at` (rows are
soft-deleted), and row level security that lets a user reach only their own
rows. Child rows must point at a car of the same user.

## Applying the migration

Run `migrations/20261213000000_user_data.sql` once, either with the Supabase CLI
(`supabase db push`) or by pasting it into the dashboard's SQL editor. It is safe
to run again. It assumes nothing about the existing `vehicles` table beyond its
name; check its column types against the file first.

## What the app does

- Every add, edit and delete is sent right away, in order.
- On sign-in, a phone with no saved cars downloads the user's data (document
  files included) and skips onboarding.
- On the first launch of the build with CloudSync, and after any failed send,
  the app uploads everything saved on the phone. That is the one-time move of
  data saved before this existed.
- Not yet: merging edits from two phones (last write wins, and a phone that has
  data never pulls), and deleting the user's rows and files on account deletion
  (`on delete cascade` removes rows once the auth user is deleted server-side).
