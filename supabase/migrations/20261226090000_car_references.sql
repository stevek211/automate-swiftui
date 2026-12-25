-- Photos of real cars that the image model copies the shape from. Private: they are never shown in the app.
create table public.car_reference_sets (
  id text primary key,
  make text not null, models text[] not null, trims text[] not null,      -- names this car goes by
  body_style text not null, cab text not null default '',
  year_from integer not null, year_to integer not null check (year_to >= year_from),  -- model years that look the same
  only_this_trim boolean not null default false,   -- too different from the ordinary car to stand in for other trims
  extras text not null default '',                 -- options on the photographed car that most don't have
  license text not null,
  created_at timestamptz not null default now()
);
create table public.car_reference_photos (
  path text primary key,                           -- in the car-references bucket
  set_id text not null references public.car_reference_sets on delete cascade,
  position integer not null,
  photographer text not null, license text not null, license_url text, source_url text not null, changes text
);
create index on public.car_reference_photos (set_id);

-- Which photos may be used. Only public domain ones until someone decides the others are all right:
--   update car_image_settings set reference_licenses = array['CC0', 'CC BY 2.0', 'CC BY 3.0', 'CC BY-SA 3.0', 'CC BY-SA 4.0'];
alter table public.car_image_settings add column reference_licenses text[] not null default array['CC0'];
-- Which photos a picture was made from, to credit them or to find the pictures again.
alter table public.car_images add column reference_id text;

alter table public.car_reference_sets enable row level security;
alter table public.car_reference_photos enable row level security;
revoke all on public.car_reference_sets, public.car_reference_photos from public, anon, authenticated;
grant all on public.car_reference_sets, public.car_reference_photos to service_role;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('car-references', 'car-references', false, 5242880, array['image/jpeg']) on conflict (id) do nothing;
