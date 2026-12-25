-- The tables the app already has in production, with the same columns.
-- Access rules here are written fresh: each person sees only their own rows, schedules are read-only.

create function public.touch_updated_at() returns trigger language plpgsql set search_path = '' as $$
begin new.updated_at = now(); return new; end $$;

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text, avatar_url text, auth_provider text,
  created_at timestamptz default now(), updated_at timestamptz default now()
);

create table public.vehicles (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  year integer not null, make text not null, model text not null, trim text, vin text,
  mileage integer not null, annual_mileage text, color text, health_score integer,
  usage text[], conditions text[], maintenance_current integer, maintenance_total integer,
  last_service timestamptz, next_service timestamptz,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(), deleted_at timestamptz
);

create table public.maintenance_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  vehicle_id uuid not null references public.vehicles (id) on delete cascade,
  name text not null, status text not null, category text, description text,
  due_date timestamptz, due_mileage integer, estimated_cost text,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);

create table public.service_logs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  vehicle_id uuid references public.vehicles (id) on delete set null,
  name text not null, date timestamptz not null, mileage integer not null, category text, cost text, shop text, notes text,
  receipt_photo_url text, odometer_photo_url text,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);

create table public.cached_recommendations (
  vehicle_id uuid primary key,
  user_id uuid references auth.users (id) on delete cascade,
  mileage_at_generation integer not null, response_json jsonb not null,
  generated_at timestamptz not null default now(), created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);

create table public.oem_maintenance_schedules (
  id uuid primary key default gen_random_uuid(),
  year integer not null, make text not null, model text not null, slug text not null unique,
  base_interval_miles integer, base_interval_months integer, base_interval_notes text,
  schedule jsonb not null, maintenance_items jsonb, footnotes jsonb,
  source_name text, source_url text, schema_version text,
  created_at timestamptz default now(), updated_at timestamptz not null default now(),
  unique (year, make, model)
);

create index on public.vehicles (user_id);
create index on public.maintenance_items (user_id);
create index on public.maintenance_items (vehicle_id);
create index on public.service_logs (user_id);
create index on public.service_logs (vehicle_id);
create index on public.cached_recommendations (user_id);

do $$ declare t text; begin
  foreach t in array array['profiles','vehicles','maintenance_items','service_logs','cached_recommendations','oem_maintenance_schedules'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('create trigger touch before update on public.%I for each row execute function public.touch_updated_at()', t);
  end loop;
  foreach t in array array['vehicles','maintenance_items','service_logs','cached_recommendations'] loop
    execute format('create policy "own rows" on public.%I for all to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id)', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
  end loop;
end $$;

create policy "own profile" on public.profiles for all to authenticated using ((select auth.uid()) = id) with check ((select auth.uid()) = id);
revoke all on public.profiles from anon;
grant select, insert, update, delete on public.profiles to authenticated;

create policy "anyone can read" on public.oem_maintenance_schedules for select to anon, authenticated using (true);
revoke all on public.oem_maintenance_schedules from anon, authenticated;
grant select on public.oem_maintenance_schedules to anon, authenticated;
grant all on all tables in schema public to service_role;
