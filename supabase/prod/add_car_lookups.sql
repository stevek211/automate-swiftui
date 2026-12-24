-- PROD ONLY. Adds the shared car schedules and the waiting list for new cars, and closes one old open table.
-- Run once, by hand, in prod's SQL editor, after a backup. Everything happens or nothing does.
-- Not in migrations/ on purpose: those build dev from nothing, and prod already has the app's own tables.
-- To take it back out: undo_car_lookups.sql.

begin;
set local lock_timeout = '5s';  -- give up rather than make the app wait

-- 1. Close the old open table. Its rows stay; nobody can reach them with the app's public key any more.
revoke all on public.cached_recommendations from public, anon, authenticated;

-- 2. New tables. The app never reads them directly, only through the two request_ functions below.
create schema private;
revoke all on schema private from public, anon, authenticated;
create table private.service_token (hash text primary key);  -- empty until the lookup service gets its prod token

create table private.lookup_use (  -- how many new cars each person asked for each day
  user_id uuid not null references auth.users (id) on delete cascade, day date not null, kind text not null,
  times integer not null default 1, primary key (user_id, day, kind)
);
alter table private.service_token enable row level security;
alter table private.lookup_use enable row level security;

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

create table public.schedule_requests (
  car_key text primary key,
  year integer not null, make text not null, model text not null, engine text not null default '',
  status text not null default 'queued' check (status in ('queued', 'working', 'failed')),
  reason text, attempts integer not null default 0, requested_by uuid references auth.users (id) on delete set null,
  requested_at timestamptz not null default now(), started_at timestamptz
);
create table public.engine_options (
  model_key text primary key,
  year integer not null, make text not null, model text not null,
  options jsonb,                         -- ["1.5L 4-cylinder turbo", ...]; null until answered
  attempts integer not null default 0, requested_at timestamptz not null default now(), started_at timestamptz
);
create table public.lookup_service (     -- one row: is the service running, and is it paused?
  only_row boolean primary key default true check (only_row), seen_at timestamptz, paused text
);
create table public.lookup_spending (day date primary key, dollars numeric not null default 0 check (dollars >= 0));
insert into public.lookup_service default values;

alter table public.car_schedules enable row level security;
alter table public.schedule_requests enable row level security;
alter table public.engine_options enable row level security;
alter table public.lookup_service enable row level security;
alter table public.lookup_spending enable row level security;
revoke all on public.car_schedules, public.schedule_requests, public.engine_options, public.lookup_service, public.lookup_spending from public, anon, authenticated;
grant all on public.car_schedules, public.schedule_requests, public.engine_options, public.lookup_service, public.lookup_spending to service_role;

create function private.touch_updated_at() returns trigger language plpgsql set search_path = '' as $$
begin new.updated_at = now(); return new; end $$;
create trigger touch before update on public.car_schedules for each row execute function private.touch_updated_at();

-- 3. Checks used by the functions below.
create function private.car_key(variadic parts text[]) returns text language sql immutable set search_path = '' as $$
  select trim(both '-' from regexp_replace(lower(array_to_string(parts, ' ')), '[^a-z0-9]+', '-', 'g')) $$;

create function private.check_car(p_year integer, p_make text, p_model text, p_engine text) returns void language plpgsql set search_path = '' as $$
begin
  if p_year is null or p_year not between 1980 and 2100 or coalesce(btrim(p_make), '') = '' or coalesce(btrim(p_model), '') = ''
     or length(p_make) > 40 or length(p_model) > 60 or length(p_engine) > 60 then raise exception 'not a car'; end if;
end $$;

create function private.check_token(p_token text) returns void language plpgsql set search_path = '' as $$
begin
  if not exists (select 1 from private.service_token where hash = encode(sha256(convert_to(coalesce(p_token, ''), 'utf8')), 'hex')) then
    raise exception 'not allowed' using errcode = '42501'; end if;
end $$;

-- Counts one new lookup for this person today; false once they've had their share. Saved cars are never counted.
create function private.may_look_up(p_kind text) returns boolean language plpgsql set search_path = '' as $$
declare allowed integer := case p_kind when 'schedule' then 5 else 10 end; n integer;
begin
  if auth.uid() is null or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then
    raise exception 'sign in first' using errcode = '42501'; end if;
  insert into private.lookup_use as u (user_id, day, kind) values (auth.uid(), (now() at time zone 'America/New_York')::date, p_kind)
    on conflict (user_id, day, kind) do update set times = u.times + 1 where u.times < allowed returning u.times into n;
  return n is not null;
end $$;

-- 4. What the app can ask. Signed-in people only.
-- Asked again and again while the app waits: answers with the saved schedule, or adds the car to the list once.
create function public.request_schedule(p_year integer, p_make text, p_model text, p_engine text default '', p_retry boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare k text; s public.car_schedules; r public.schedule_requests; v public.lookup_service;
begin
  p_engine := coalesce(btrim(p_engine), ''); perform private.check_car(p_year, p_make, p_model, p_engine);
  k := private.car_key(p_year::text, p_make, p_model, p_engine);
  select * into s from public.car_schedules where car_key = k;
  -- "Nothing found" is looked up again after 30 days; a found schedule is kept.
  if found and not (s.source = 'none' and s.looked_up_on < current_date - 30) then
    return jsonb_build_object('status', 'ready', 'schedule', jsonb_build_object('source', s.source, 'label', s.label, 'guides', s.guides, 'services', s.services));
  end if;
  select * into r from public.schedule_requests where car_key = k;
  if not found then
    if (select count(*) from public.schedule_requests where status <> 'failed') >= 50 then
      return jsonb_build_object('status', 'failed', 'reason', 'busy'); end if;
    if not private.may_look_up('schedule') then
      return jsonb_build_object('status', 'failed', 'reason', 'daily_limit'); end if;
    insert into public.schedule_requests (car_key, year, make, model, engine, requested_by)
      values (k, p_year, btrim(p_make), btrim(p_model), p_engine, auth.uid()) on conflict do nothing;
    select * into r from public.schedule_requests where car_key = k;
  elsif r.status = 'failed' and p_retry then
    if not private.may_look_up('schedule') then
      return jsonb_build_object('status', 'failed', 'reason', 'daily_limit'); end if;
    update public.schedule_requests set status = 'queued', reason = null, attempts = 0, requested_at = now() where car_key = k returning * into r;
  end if;
  select * into v from public.lookup_service;
  return jsonb_build_object('status', r.status, 'reason', r.reason, 'paused', v.paused,
    'service_running', coalesce(v.seen_at > now() - interval '90 seconds', false));
end $$;

create function public.request_engines(p_year integer, p_make text, p_model text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare k text; o jsonb;
begin
  perform private.check_car(p_year, p_make, p_model, '');
  k := private.car_key(p_year::text, p_make, p_model);
  select options into o from public.engine_options where model_key = k;
  if not found and (select count(*) from public.engine_options where options is null) < 50 then
    if not private.may_look_up('engines') then return '[]'; end if;  -- the app reads this as "we don't know" and carries on
    insert into public.engine_options (model_key, year, make, model) values (k, p_year, btrim(p_make), btrim(p_model)) on conflict do nothing;
  end if;
  return o;
end $$;

-- 5. For the lookup service only: each one checks its token first.
create function public.service_beat(p_token text, p_paused text default null) returns void language plpgsql security definer set search_path = '' as $$
begin perform private.check_token(p_token); update public.lookup_service set seen_at = now(), paused = p_paused where only_row; end $$;

create function public.service_next(p_token text, p_kind text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare j jsonb;
begin
  perform private.check_token(p_token);
  if p_kind = 'engines' then
    update public.engine_options set started_at = now(), attempts = attempts + 1 where model_key = (
      select model_key from public.engine_options where options is null and attempts < 3 and (started_at is null or started_at < now() - interval '2 minutes')
      order by requested_at limit 1 for update skip locked) returning to_jsonb(engine_options.*) into j;
  else
    update public.schedule_requests set status = 'failed', reason = 'lookup_failed', started_at = null
      where status = 'working' and started_at < now() - interval '30 minutes' and attempts >= 3;
    -- A car left "working" for 30 minutes means the service was stopped part way: pick it up again.
    update public.schedule_requests set status = 'working', started_at = now(), attempts = attempts + 1 where car_key = (
      select car_key from public.schedule_requests where status = 'queued' or (status = 'working' and started_at < now() - interval '30 minutes')
      order by requested_at limit 1 for update skip locked) returning to_jsonb(schedule_requests.*) into j;
  end if;
  return j;
end $$;

create function public.service_save(p_token text, p_key text, p_source text, p_label text, p_guides jsonb, p_services jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare r public.schedule_requests;
begin
  perform private.check_token(p_token);
  delete from public.schedule_requests where car_key = p_key returning * into r;
  if not found then raise exception 'nobody asked for %', p_key; end if;
  insert into public.car_schedules (year, make, model, engine, car_key, source, label, guides, services, looked_up_on)
    values (r.year, r.make, r.model, r.engine, p_key, p_source, p_label, coalesce(p_guides, '{}'), coalesce(p_services, '{}'), current_date)
  on conflict (car_key) do update set source = excluded.source, label = excluded.label, guides = excluded.guides, services = excluded.services, looked_up_on = excluded.looked_up_on;
end $$;

create function public.service_not_saved(p_token text, p_key text, p_reason text, p_again boolean) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.check_token(p_token);
  update public.schedule_requests set status = case when p_again then 'queued' else 'failed' end, reason = p_reason, started_at = null where car_key = p_key;
end $$;

create function public.service_save_engines(p_token text, p_key text, p_options jsonb) returns void language plpgsql security definer set search_path = '' as $$
begin perform private.check_token(p_token); update public.engine_options set options = p_options where model_key = p_key; end $$;

-- Adds what was just spent (or 0) and answers with today's total. A day is a day in New York.
create function public.service_spend(p_token text, p_dollars numeric default 0) returns numeric language plpgsql security definer set search_path = '' as $$
declare t numeric;
begin
  perform private.check_token(p_token);
  insert into public.lookup_spending as s (day, dollars) values ((now() at time zone 'America/New_York')::date, coalesce(p_dollars, 0))
    on conflict (day) do update set dollars = s.dollars + excluded.dollars returning s.dollars into t;
  return t;
end $$;

-- 6. Who may call what. Only the new functions are named, so nothing that was here before changes.
revoke all on all functions in schema private from public, anon, authenticated;
revoke all on function public.request_schedule, public.request_engines,
  public.service_beat, public.service_next, public.service_save, public.service_not_saved, public.service_save_engines, public.service_spend from public, anon, authenticated;
grant execute on function public.request_schedule, public.request_engines to authenticated;
grant execute on function public.service_beat, public.service_next, public.service_save, public.service_not_saved, public.service_save_engines, public.service_spend to anon;

commit;
