-- Lets the app back up everything a person saves, and bring it back on a new phone (Services/CloudSync.swift).
-- Only adds: no existing column, row or access rule changes. Safe to run twice.
-- Works on dev and on prod, where it is run once by hand in the SQL editor, after a backup
-- and BEFORE a build with CloudSync is released: without these columns every save is refused.

begin;
set local lock_timeout = '5s';  -- give up rather than make the app wait

-- 1. What the existing tables are missing.
alter table public.vehicles
  add column if not exists mileage_updated_at timestamptz,
  add column if not exists body_style text,
  add column if not exists engine text;
alter table public.service_logs add column if not exists deleted_at timestamptz;
alter table public.maintenance_items
  add column if not exists estimated_cost_low numeric,
  add column if not exists estimated_cost_high numeric,
  add column if not exists diy_difficulty integer,
  add column if not exists deleted_at timestamptz;

-- Lets the new tables require that a car belongs to the same person as the row about it.
create unique index if not exists vehicles_id_user_id_key on public.vehicles (id, user_id);

-- 2. Receipts, insurance cards, registration. The file is in the bucket below, at storage_path.
create table if not exists public.vehicle_documents (
  id uuid primary key,
  user_id uuid not null references auth.users (id) on delete cascade, vehicle_id uuid not null,
  title text not null, category text not null, kind text not null check (kind in ('image', 'pdf')),
  file_name text not null, storage_path text not null, added_at timestamptz not null,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(), deleted_at timestamptz,
  foreign key (vehicle_id, user_id) references public.vehicles (id, user_id) on delete cascade
);
create index if not exists vehicle_documents_user_id_idx on public.vehicle_documents (user_id);

-- 3. The schedule each car is using, as the app shows it. (The shared lookups are in car_schedules.)
create table if not exists public.vehicle_oem_schedules (
  vehicle_id uuid primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  items jsonb not null default '[]', sources jsonb not null default '[]',
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(), deleted_at timestamptz,
  foreign key (vehicle_id, user_id) references public.vehicles (id, user_id) on delete cascade
);
create index if not exists vehicle_oem_schedules_user_id_idx on public.vehicle_oem_schedules (user_id);

-- 4. Each person reaches only their own rows.
create or replace function public.set_updated_at() returns trigger language plpgsql set search_path = '' as $$
begin new.updated_at = now(); return new; end $$;
revoke all on function public.set_updated_at() from public, anon, authenticated;

do $$ declare t text; begin
  foreach t in array array['vehicle_documents', 'vehicle_oem_schedules'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    execute format('grant all on public.%I to service_role', t);
    execute format('drop policy if exists "own rows" on public.%I', t);
    execute format('create policy "own rows" on public.%I for all to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id)', t);
    execute format('drop trigger if exists touch on public.%I', t);
    execute format('create trigger touch before update on public.%I for each row execute function public.set_updated_at()', t);
  end loop;
end $$;

-- 5. A private place for the files, one folder per person.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('vehicle-documents', 'vehicle-documents', false, 20971520, array['image/jpeg', 'application/pdf'])
on conflict (id) do nothing;

drop policy if exists "own document files" on storage.objects;
create policy "own document files" on storage.objects for all to authenticated
  using (bucket_id = 'vehicle-documents' and (storage.foldername(name))[1] = (select auth.uid())::text)
  with check (bucket_id = 'vehicle-documents' and (storage.foldername(name))[1] = (select auth.uid())::text);

commit;
