-- PROD ONLY. Takes add_full_guide_items.sql back out. The 14 main services stay; the other items are deleted.
-- Stop the new lookup service first, and start the old one afterwards.

begin;
set local lock_timeout = '5s';
drop function public.service_save(text, text, text, text, jsonb, jsonb, jsonb, integer);
create or replace function public.request_schedule(p_year integer, p_make text, p_model text, p_engine text default '', p_retry boolean default false)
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
      order by requested_at limit 1 for update skip locked) returning to_jsonb(schedule_requests.*) into j;
  end if;
  return j;
end $$;

create or replace function public.service_save(p_token text, p_key text, p_source text, p_label text, p_guides jsonb, p_services jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare r public.schedule_requests;
begin
  perform private.check_token(p_token);
  delete from public.schedule_requests where car_key = p_key returning * into r;
  if not found then raise exception 'nobody asked for %', p_key; end if;
  insert into public.car_schedules (year, make, model, engine, car_key, source, label, guides, services, looked_up_on)
    values (r.year, r.make, r.model, r.engine, p_key, p_source, p_label, coalesce(p_guides, '{}'), coalesce(p_services, '{}'), current_date)
  on conflict (car_key) do update set source = excluded.source, label = excluded.label, guides = excluded.guides, services = excluded.services, looked_up_on = excluded.looked_up_on;
end $$;
revoke all on function public.service_save from public, anon, authenticated;
grant execute on function public.service_save to anon;
delete from public.schedule_requests where reread;
alter table public.schedule_requests drop column reread;
alter table public.car_schedules drop column items, drop column format;   -- their checks go with them

commit;
