-- User data tables for AutoGuard.
--
-- Until now the app kept everything except the account in JSON files on the
-- phone, and wrote only `vehicles` to Supabase. This migration adds tables for
-- the rest of the user's data, a private Storage bucket for document files, and
-- row level security so each user can only reach their own rows.
--
-- The app stays local-first: it still writes its JSON files, and mirrors every
-- change here (see Services/CloudSync.swift). Rows are soft-deleted (deleted_at)
-- like vehicles already were.
--
-- Safe to run on the live project: every statement is "if not exists" or
-- idempotent. GUESS: the live `vehicles` table was made by hand in the
-- dashboard and isn't in the repo, so the column types below are inferred from
-- what SupabaseManager.upsertVehicle sent. Compare with the live table first.

-- ---------------------------------------------------------------------------
-- Shared: keep updated_at current
-- ---------------------------------------------------------------------------

create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- vehicles (exists already; create if missing, then add what the app now sends)
-- ---------------------------------------------------------------------------

create table if not exists public.vehicles (
  id                  uuid primary key,
  user_id             uuid not null default auth.uid() references auth.users (id) on delete cascade,
  year                integer not null,
  make                text not null,
  model               text not null,
  trim                text,
  mileage             integer not null default 0,
  color               text,
  vin                 text,
  health_score        integer,
  last_service        timestamptz,
  next_service        timestamptz,
  maintenance_current integer,
  maintenance_total   integer,
  usage               text[] not null default '{}',
  conditions          text[] not null default '{}',
  annual_mileage      text,
  created_at          timestamptz not null default now(),
  deleted_at          timestamptz
);

alter table public.vehicles add column if not exists mileage_updated_at timestamptz;
alter table public.vehicles add column if not exists body_style text;
alter table public.vehicles add column if not exists updated_at timestamptz not null default now();
alter table public.vehicles add column if not exists deleted_at timestamptz;

-- Lets child tables require that a row's vehicle belongs to the same user.
do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'vehicles_id_user_id_key'
  ) then
    alter table public.vehicles add constraint vehicles_id_user_id_key unique (id, user_id);
  end if;
end;
$$;

create index if not exists vehicles_user_id_idx on public.vehicles (user_id);

-- ---------------------------------------------------------------------------
-- service_logs: services the user logged, plus the "AutoGuard Baseline"
-- estimates made from the add-car questions (is_baseline marks those).
-- ---------------------------------------------------------------------------

create table if not exists public.service_logs (
  id            uuid primary key,
  user_id       uuid not null default auth.uid() references auth.users (id) on delete cascade,
  vehicle_id    uuid not null,
  name          text not null,
  service_date  timestamptz not null,
  mileage       integer not null,
  cost          numeric(10, 2) not null default 0,
  shop          text,
  notes         text,
  category      text not null,              -- ServiceCategory raw value ("Oil", "Brakes", ...)
  is_baseline   boolean generated always as (coalesce(shop = 'AutoGuard Baseline', false)) stored,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  deleted_at    timestamptz,
  foreign key (vehicle_id, user_id) references public.vehicles (id, user_id) on delete cascade
);

create index if not exists service_logs_user_id_idx on public.service_logs (user_id);
create index if not exists service_logs_vehicle_id_idx on public.service_logs (vehicle_id, service_date desc);

-- ---------------------------------------------------------------------------
-- maintenance_items: the car's upcoming / overdue items. category prefixes
-- "ai-" and "baseline-" mark generated items, as in the app.
-- ---------------------------------------------------------------------------

create table if not exists public.maintenance_items (
  id                  uuid primary key,
  user_id             uuid not null default auth.uid() references auth.users (id) on delete cascade,
  vehicle_id          uuid not null,
  name                text not null,
  status              text not null,          -- MaintenanceStatus raw value ("Overdue", "Due Soon", ...)
  due_date            timestamptz,
  due_mileage         integer,
  description         text not null default '',
  estimated_cost_low  numeric(10, 2) not null default 0,
  estimated_cost_high numeric(10, 2) not null default 0,
  category            text not null,
  diy_difficulty      smallint not null default 1 check (diy_difficulty between 1 and 5),
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  deleted_at          timestamptz,
  foreign key (vehicle_id, user_id) references public.vehicles (id, user_id) on delete cascade
);

create index if not exists maintenance_items_user_id_idx on public.maintenance_items (user_id);
create index if not exists maintenance_items_vehicle_id_idx on public.maintenance_items (vehicle_id);

-- ---------------------------------------------------------------------------
-- vehicle_documents: receipts, insurance cards, registration. The file itself
-- is in the vehicle-documents Storage bucket at storage_path
-- ("<user id>/<document id>.jpg|pdf").
-- ---------------------------------------------------------------------------

create table if not exists public.vehicle_documents (
  id            uuid primary key,
  user_id       uuid not null default auth.uid() references auth.users (id) on delete cascade,
  vehicle_id    uuid not null,
  title         text not null,
  category      text not null,              -- DocumentCategory raw value ("Receipts", ...)
  kind          text not null check (kind in ('image', 'pdf')),
  file_name     text not null,
  storage_path  text not null,
  added_at      timestamptz not null,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  deleted_at    timestamptz,
  foreign key (vehicle_id, user_id) references public.vehicles (id, user_id) on delete cascade
);

create index if not exists vehicle_documents_user_id_idx on public.vehicle_documents (user_id);

-- ---------------------------------------------------------------------------
-- vehicle_oem_schedules: the manufacturer schedule fetched for a car and its
-- sources. Kept as JSON because the app only ever reads it whole.
-- ---------------------------------------------------------------------------

create table if not exists public.vehicle_oem_schedules (
  vehicle_id  uuid primary key,
  user_id     uuid not null default auth.uid() references auth.users (id) on delete cascade,
  items       jsonb not null default '[]',  -- [OEMScheduleItemInput]
  sources     jsonb not null default '[]',  -- [OEMScheduleSource]
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  deleted_at  timestamptz,
  foreign key (vehicle_id, user_id) references public.vehicles (id, user_id) on delete cascade
);

create index if not exists vehicle_oem_schedules_user_id_idx on public.vehicle_oem_schedules (user_id);

-- ---------------------------------------------------------------------------
-- updated_at triggers and row level security (owner-only) on every table
-- ---------------------------------------------------------------------------

do $$
declare
  t text;
begin
  foreach t in array array['vehicles', 'service_logs', 'maintenance_items', 'vehicle_documents', 'vehicle_oem_schedules']
  loop
    execute format('drop trigger if exists set_updated_at on public.%I', t);
    execute format(
      'create trigger set_updated_at before update on public.%I
         for each row execute function public.set_updated_at()', t);

    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists "Owner can do everything" on public.%I', t);
    execute format(
      'create policy "Owner can do everything" on public.%I
         for all to authenticated
         using ((select auth.uid()) = user_id)
         with check ((select auth.uid()) = user_id)', t);
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- Storage: private bucket for document files, one folder per user
-- ---------------------------------------------------------------------------

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('vehicle-documents', 'vehicle-documents', false, 20971520, array['image/jpeg', 'application/pdf'])
on conflict (id) do nothing;

drop policy if exists "Owner can read own document files" on storage.objects;
create policy "Owner can read own document files" on storage.objects
  for select to authenticated
  using (bucket_id = 'vehicle-documents' and (storage.foldername(name))[1] = (select auth.uid())::text);

drop policy if exists "Owner can upload own document files" on storage.objects;
create policy "Owner can upload own document files" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'vehicle-documents' and (storage.foldername(name))[1] = (select auth.uid())::text);

drop policy if exists "Owner can replace own document files" on storage.objects;
create policy "Owner can replace own document files" on storage.objects
  for update to authenticated
  using (bucket_id = 'vehicle-documents' and (storage.foldername(name))[1] = (select auth.uid())::text);

drop policy if exists "Owner can delete own document files" on storage.objects;
create policy "Owner can delete own document files" on storage.objects
  for delete to authenticated
  using (bucket_id = 'vehicle-documents' and (storage.foldername(name))[1] = (select auth.uid())::text);
