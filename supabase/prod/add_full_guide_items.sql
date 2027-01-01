-- PROD ONLY. Adds the full list of guide items to the saved car schedules. Run once, by hand, in prod's SQL editor, after a backup,
-- and before the new lookup service is started. STOP THE OLD LOOKUP SERVICE FIRST: it would read saved cars again
-- and save them in the old format, every time somebody opens one. Everything happens or nothing does. To take it back out: undo_full_guide_items.sql.
-- From then on, each saved car that somebody opens in the new app is read again once. That costs money, within the daily limit.
-- Same as migrations/20261231090000_full_guide_items.sql, plus prod's own limits per person.

begin;
set local lock_timeout = '5s';  -- give up rather than make the app wait

alter table public.car_schedules
  add column items jsonb not null default '[]',       -- [{"name", "action", "due", "first_miles", "every_miles", "page", "quote", ...}]
  add column format integer not null default 1,
  add constraint items_is_a_list check (jsonb_typeof(items) = 'array'),
  add constraint items_need_a_guide check (items = '[]' or source in ('carmaker', 'neighbor_year'));

alter table public.schedule_requests add column reread boolean not null default false;  -- nobody is waiting for this one

create or replace function public.request_schedule(p_year integer, p_make text, p_model text, p_engine text default '', p_retry boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare k text; s public.car_schedules; r public.schedule_requests; v public.lookup_service;
begin
  p_engine := coalesce(btrim(p_engine), ''); perform private.check_car(p_year, p_make, p_model, p_engine);
  k := private.car_key(p_year::text, p_make, p_model, p_engine);
  select * into s from public.car_schedules where car_key = k;
  -- "Nothing found" is looked up again after 30 days; a found schedule is kept.
  if found and not (s.source = 'none' and s.looked_up_on < current_date - 30) then
    -- Saved before the full list existed: answer now, and read the guide again when there's time. One try; a failed one stays failed.
    if s.format < 2 and s.source in ('carmaker', 'neighbor_year')
       and (select count(*) from public.schedule_requests where status <> 'failed') < 25 then
      insert into public.schedule_requests (car_key, year, make, model, engine, reread)
        values (k, s.year, s.make, s.model, s.engine, true) on conflict do nothing;
    end if;
    return jsonb_build_object('status', 'ready', 'schedule', jsonb_build_object('source', s.source, 'label', s.label, 'guides', s.guides,
      'services', s.services, 'items', s.items, 'format', s.format));
  end if;
  select * into r from public.schedule_requests where car_key = k;
  if not found then
    if (select count(*) from public.schedule_requests where status <> 'failed' and not reread) >= 50 then
      return jsonb_build_object('status', 'failed', 'reason', 'busy'); end if;
    if not private.may_look_up('schedule') then
      return jsonb_build_object('status', 'failed', 'reason', 'daily_limit'); end if;
    insert into public.schedule_requests (car_key, year, make, model, engine, requested_by)
      values (k, p_year, btrim(p_make), btrim(p_model), p_engine, auth.uid()) on conflict do nothing;
    select * into r from public.schedule_requests where car_key = k;
  elsif r.status = 'failed' and p_retry then
    if not private.may_look_up('schedule') then
      return jsonb_build_object('status', 'failed', 'reason', 'daily_limit'); end if;
    update public.schedule_requests set status = 'queued', reason = null, attempts = 0, requested_at = now(), reread = false where car_key = k returning * into r;
  end if;
  select * into v from public.lookup_service;
  return jsonb_build_object('status', r.status, 'reason', r.reason, 'paused', v.paused,
    'service_running', coalesce(v.seen_at > now() - interval '90 seconds', false));
end $$;

-- As before, but cars somebody is waiting for come first.
create or replace function public.service_next(p_token text, p_kind text) returns jsonb language plpgsql security definer set search_path = '' as $$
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
      order by reread, requested_at limit 1 for update skip locked) returning to_jsonb(schedule_requests.*) into j;
  end if;
  return j;
end $$;

-- As before, with the full list. A second reading that found a worse source never replaces a saved schedule.
drop function public.service_save(text, text, text, text, jsonb, jsonb);
create function public.service_save(p_token text, p_key text, p_source text, p_label text, p_guides jsonb, p_services jsonb, p_items jsonb default '[]', p_format integer default 1)
returns void language plpgsql security definer set search_path = '' as $$
declare r public.schedule_requests; kept text; best text[] := array['carmaker', 'neighbor_year', 'dealers', 'none'];
begin
  perform private.check_token(p_token);
  delete from public.schedule_requests where car_key = p_key returning * into r;
  if not found then raise exception 'nobody asked for %', p_key; end if;
  select source into kept from public.car_schedules where car_key = p_key;
  if array_position(best, kept) < array_position(best, p_source) then
    update public.car_schedules set format = p_format where car_key = p_key; return;     -- checked again, nothing better
  end if;
  insert into public.car_schedules (year, make, model, engine, car_key, source, label, guides, services, items, format, looked_up_on)
    values (r.year, r.make, r.model, r.engine, p_key, p_source, p_label, coalesce(p_guides, '{}'), coalesce(p_services, '{}'), coalesce(p_items, '[]'), p_format, current_date)
  on conflict (car_key) do update set source = excluded.source, label = excluded.label, guides = excluded.guides, services = excluded.services,
    items = excluded.items, format = excluded.format, looked_up_on = excluded.looked_up_on;
end $$;
revoke all on function public.service_save from public, anon, authenticated;
grant execute on function public.service_save to anon;

commit;
