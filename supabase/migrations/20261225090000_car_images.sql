-- Car pictures made with OpenAI: each one is paid for once, then shared by everyone with that car.
-- Only the car-image Edge Function reads or writes here (service_role). The app never touches these tables.
-- Adds new things only, so prod can run this same file by hand.

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

-- The switches. Change them here and they apply to the next request, no deploy needed:
--   update car_image_settings set enabled = false;
create table public.car_image_settings (
  only_row boolean primary key default true check (only_row),
  enabled boolean not null default true,              -- false: pictures already made are still served, no new ones
  daily_dollars numeric not null default 5,           -- all spending, per New York day
  images_per_person integer not null default 6,       -- new pictures one person can cause per day
  lookups_per_person integer not null default 30,     -- new car + color lookups one person can cause per day
  max_attempts integer not null default 2,            -- paid tries per picture before giving up
  image_version integer not null default 1            -- raise after changing the prompt, to remake every picture
);
insert into public.car_image_settings default values;

-- What someone typed or picked, and the car and factory color it turned out to be.
-- Fix a row by hand (a paint code from the carmaker, say) and set color_source = 'verified'.
create table public.car_image_specs (
  spec_key text primary key,
  real_car boolean not null,
  year integer not null, make text not null, model text not null, trim text not null default '',
  body_style text not null, generation text not null default '',
  color_name text not null, color_rgb integer[],
  paint_code text,                                    -- only ever filled in by hand, never by a model
  color_source text not null check (color_source in ('verified', 'catalog', 'model', 'generic')),
  shades jsonb not null default '[]',                 -- other factory colors that fit: [{"name", "rgb"}]
  created_at timestamptz not null default now(),
  constraint code_is_verified check (paint_code is null or color_source = 'verified')
);

create table public.car_images (
  cache_key text primary key,                         -- "2020_bmw_m2_cs_coupe_misano_blue_metallic_270_us_v1"
  spec jsonb not null, angle integer not null, version integer not null,
  status text not null default 'queued' check (status in ('queued', 'working', 'ready', 'failed')),
  path text,                                          -- in the car-images bucket; for a failed one, the last try
  needs_review boolean not null default false, checks jsonb, error text,
  attempts integer not null default 0, started_at timestamptz, retry_at timestamptz,
  model text, dollars numeric not null default 0, latency_ms integer,
  hits integer not null default 0,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  constraint ready_has_path check (status <> 'ready' or path is not null)
);
create index on public.car_images (needs_review) where needs_review;

create table public.car_image_days (                  -- every request answered with a saved picture is a hit; share served from the library = 1 - made / hits
  day date primary key, hits integer not null default 0, made integer not null default 0,
  rejected integer not null default 0, errors integer not null default 0, dollars numeric not null default 0
);
create table private.car_image_use (
  user_id uuid not null references auth.users (id) on delete cascade, day date not null, kind text not null,
  times integer not null default 0, primary key (user_id, day, kind)
);

alter table public.car_image_settings enable row level security;
alter table public.car_image_specs enable row level security;
alter table public.car_images enable row level security;
alter table public.car_image_days enable row level security;
alter table private.car_image_use enable row level security;
revoke all on public.car_image_settings, public.car_image_specs, public.car_images, public.car_image_days from public, anon, authenticated;
grant all on public.car_image_settings, public.car_image_specs, public.car_images, public.car_image_days to service_role;

-- Public, so pictures come straight from the CDN. They show a kind of car, never a person's car.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('car-images', 'car-images', true, 5242880, array['image/png']) on conflict (id) do nothing;

create function private.car_image_today() returns date language sql stable set search_path = '' as
  $$ select (now() at time zone 'America/New_York')::date $$;

-- May we spend this much for this person now? If so, sets the money aside before any is spent, so a
-- burst of requests can't slip past the limit together. Answers 'ok' or why not.
create function public.car_image_reserve(p_user uuid, p_kind text, p_dollars numeric) returns text
language plpgsql security definer set search_path = '' as $$
declare s public.car_image_settings; d date := private.car_image_today(); spent numeric; most integer; n integer;
begin
  select * into s from public.car_image_settings;
  if not s.enabled then return 'disabled'; end if;
  insert into public.car_image_days (day) values (d) on conflict do nothing;
  select dollars into spent from public.car_image_days where day = d for update;
  if spent + p_dollars > s.daily_dollars then return 'daily_limit'; end if;
  most := case p_kind when 'image' then s.images_per_person else s.lookups_per_person end;
  insert into private.car_image_use (user_id, day, kind) values (p_user, d, p_kind) on conflict do nothing;
  update private.car_image_use set times = times + 1
    where user_id = p_user and day = d and kind = p_kind and times < most returning times into n;
  if n is null then return 'person_limit'; end if;
  update public.car_image_days set dollars = dollars + p_dollars where day = d;
  return 'ok';
end $$;

-- Corrects a reservation to what it really cost.
create function public.car_image_settle(p_reserved numeric, p_actual numeric) returns void
language sql security definer set search_path = '' as $$
  insert into public.car_image_days as t (day, dollars) values (private.car_image_today(), greatest(p_actual - p_reserved, 0))
  on conflict (day) do update set dollars = greatest(t.dollars + p_actual - p_reserved, 0) $$;

-- Asked every time the app wants a picture. The row lock means only one caller is ever told to make it.
-- state: ready | claimed (you make it) | working (someone else is) | failed | later (reason says why)
create function public.car_image_claim(p_key text, p_spec jsonb, p_angle integer, p_version integer, p_user uuid, p_reserve numeric)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare i public.car_images; most integer; answer text;
begin
  insert into public.car_images (cache_key, spec, angle, version) values (p_key, p_spec, p_angle, p_version) on conflict do nothing;
  select * into i from public.car_images where cache_key = p_key for update;
  if i.status = 'ready' then
    update public.car_images set hits = hits + 1 where cache_key = p_key;
    insert into public.car_image_days as t (day, hits) values (private.car_image_today(), 1)
      on conflict (day) do update set hits = t.hits + 1;
    return jsonb_build_object('state', 'ready', 'path', i.path);
  end if;
  if i.status = 'failed' then return jsonb_build_object('state', 'failed'); end if;
  -- A try left "working" for 5 minutes was cut off part way.
  if i.status = 'working' and i.started_at > now() - interval '5 minutes' then return jsonb_build_object('state', 'working'); end if;
  select max_attempts into most from public.car_image_settings;
  if i.attempts >= most then
    update public.car_images set status = 'failed', updated_at = now() where cache_key = p_key;
    return jsonb_build_object('state', 'failed');
  end if;
  if i.retry_at > now() then return jsonb_build_object('state', 'later', 'reason', 'retry_soon'); end if;
  answer := public.car_image_reserve(p_user, 'image', p_reserve);
  if answer <> 'ok' then return jsonb_build_object('state', 'later', 'reason', answer); end if;
  update public.car_images set status = 'working', attempts = attempts + 1, started_at = now(), retry_at = null, updated_at = now()
    where cache_key = p_key returning * into i;
  return jsonb_build_object('state', 'claimed', 'attempt', i.attempts);
end $$;

-- p_outcome: ready | rejected (made, but wrong) | error (nothing made; p_free when it cost nothing, which doesn't use up a try)
create function public.car_image_finish(p_key text, p_attempt integer, p_outcome text, p_path text, p_review boolean, p_checks jsonb,
  p_error text, p_free boolean, p_reserved numeric, p_dollars numeric, p_latency integer, p_model text)
returns void language plpgsql security definer set search_path = '' as $$
declare most integer; d date := private.car_image_today();
begin
  select max_attempts into most from public.car_image_settings;
  update public.car_images set
    status = case when p_outcome = 'ready' then 'ready' when attempts >= most and not p_free then 'failed' else 'queued' end,
    attempts = attempts - case when p_free then 1 else 0 end,
    retry_at = case when p_outcome = 'error' then now() + interval '5 minutes' end,
    path = coalesce(p_path, path), needs_review = p_review or p_outcome = 'rejected', checks = p_checks, error = p_error,
    dollars = dollars + p_dollars, latency_ms = p_latency, model = p_model, updated_at = now()
  where cache_key = p_key and status = 'working' and attempts = p_attempt;  -- a cut-off try reporting late changes nothing
  perform public.car_image_settle(p_reserved, p_dollars);
  update public.car_image_days set made = made + (p_outcome = 'ready')::int,
    rejected = rejected + (p_outcome = 'rejected')::int, errors = errors + (p_outcome = 'error')::int where day = d;
end $$;

-- For you, in the SQL editor: select car_image_remake('2020_bmw_m2_...');  The next person to open that car gets a new picture.
create function public.car_image_remake(p_key text) returns void language sql security definer set search_path = '' as $$
  update public.car_images set status = 'queued', attempts = 0, retry_at = null, needs_review = false, updated_at = now() where cache_key = p_key $$;

revoke all on function public.car_image_reserve, public.car_image_settle, public.car_image_claim, public.car_image_finish, public.car_image_remake,
  private.car_image_today from public, anon, authenticated;
grant execute on function public.car_image_reserve, public.car_image_settle, public.car_image_claim, public.car_image_finish, public.car_image_remake to service_role;
