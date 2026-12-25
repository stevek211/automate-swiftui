# Supabase

The app keeps the signed-in user's data on the phone (JSON files) and mirrors
every change to Supabase through `Services/CloudSync.swift`.

## Tables

| Table | Holds | From |
|---|---|---|
| `vehicles` | cars | `Vehicle` |
| `service_logs` | logged services and "AutoGuard Baseline" estimates | `ServiceLog` |
| `maintenance_items` | upcoming / overdue items | `MaintenanceItem` |
| `vehicle_documents` | receipts, insurance, registration; file in Storage bucket `vehicle-documents` at `<user id>/<file name>` | `VehicleDocument` |
| `vehicle_oem_schedules` | manufacturer schedule and its sources, as JSON, one row per car | `OEMScheduleItemInput`, `OEMScheduleSource` |

Every table has `user_id`, `created_at`, `updated_at` and `deleted_at` (rows are
soft-deleted; deleted files are removed for good), and row level security that
lets a user reach only their own rows.

## Applying the migration

`migrations/20261224110000_user_backup.sql` only adds columns, two tables and a
private bucket, and is safe to run twice. Dev gets it with `supabase db push`.
For prod, take a backup (`prod/backup_app_data.sql`), then paste it into the SQL
editor. **Do this before releasing a build with CloudSync**: without the new
columns the server refuses every car the app sends.

Then run `migrations/20261224120000_service_receipt_link.sql` the same way. It adds
the one column that remembers which receipt belongs to which service.

`prod/check_car_lookups.sql` expects 21 access rules in prod. This adds two.

## What the app does

- Every add, edit and delete is sent right away, in order.
- On sign-in, a phone with no saved cars downloads the user's data and skips
  onboarding; receipts and other files follow in the background. If that fails,
  it is tried again and merged with anything added meanwhile.
- The first launch of the build with CloudSync uploads everything saved on the
  phone. So does any launch or return to the app after a failed or interrupted send.
- Not yet: merging edits from two phones (last write wins, and a phone that had
  data before this never pulls), setup answers for a schedule still being looked
  up, and deleting the user's rows and files on account deletion.
