-- Looking up a new car. The app asks for a car; if it isn't saved yet the car joins a waiting list,
-- and the lookup service works through the list and saves each result in car_schedules.
-- The app can only call the two request_ functions. The service proves itself with a token, stored here only as a hash,
-- that can do nothing except this work: it cannot read people, their cars or their logs.

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;
create table private.service_token (hash text primary key);

create table public.schedule_requests (
  car_key text primary key,
  year integer not null, make text not null, model text not null, engine text not null default '',
  status text not null default 'queued' check (status in ('queued', 'working', 'failed')),
  reason text, attempts integer not null default 0, requested_by uuid,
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
insert into public.lookup_service default values;
alter table public.schedule_requests enable row level security;
alter table public.engine_options enable row level security;
alter table public.lookup_service enable row level security;
revoke all on public.schedule_requests, public.engine_options, public.lookup_service from anon, authenticated;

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
    insert into public.schedule_requests (car_key, year, make, model, engine, requested_by)
      values (k, p_year, btrim(p_make), btrim(p_model), p_engine, auth.uid()) on conflict do nothing;
    select * into r from public.schedule_requests where car_key = k;
  elsif r.status = 'failed' and p_retry then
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
    insert into public.engine_options (model_key, year, make, model) values (k, p_year, btrim(p_make), btrim(p_model)) on conflict do nothing;
  end if;
  return o;
end $$;

-- For the lookup service only.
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

revoke all on all functions in schema public from public, anon, authenticated;
revoke all on all functions in schema private from public, anon, authenticated;
grant execute on function public.request_schedule, public.request_engines to authenticated;
grant execute on function public.service_beat, public.service_next, public.service_save, public.service_not_saved, public.service_save_engines to anon;
grant execute on all functions in schema public to service_role;
grant all on all tables in schema public to service_role;
