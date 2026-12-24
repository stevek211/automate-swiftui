-- One row per car (year, make, model, engine): looked up once, then shared by everyone who has that car.
-- The app can only read. Only the server writes.

create table public.car_schedules (
  id uuid primary key default gen_random_uuid(),
  year integer not null check (year between 1980 and 2100),
  make text not null, model text not null, trim text not null default '', engine text not null default '',
  car_key text not null unique,          -- "2018-alfa-romeo-giulia-2-0l"
  source text not null check (source in ('carmaker', 'neighbor_year', 'dealers', 'none')),
  label text,                            -- shown in the app, e.g. "Estimate, based on the 2022 guide"
  guides jsonb not null default '{}',    -- {"2018": "https://..."}
  services jsonb not null default '{}',  -- one entry per service: due, first_miles, every_miles, status, quote, page
  looked_up_on date not null,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  -- a mileage that is not from this car's own guide can never be saved without its label
  constraint label_required check (source = 'carmaker' or nullif(btrim(label), '') is not null),
  constraint nothing_found_is_empty check (source <> 'none' or services = '{}')
);
create index on public.car_schedules (year, make, model);
create trigger touch before update on public.car_schedules for each row execute function public.touch_updated_at();

alter table public.car_schedules enable row level security;
create policy "anyone can read" on public.car_schedules for select to anon, authenticated using (true);
revoke all on public.car_schedules from anon, authenticated;
grant select on public.car_schedules to anon, authenticated;
grant all on public.car_schedules to service_role;
