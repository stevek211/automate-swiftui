-- What the lookup service has spent each day, kept here so a restart, or a second copy running elsewhere, can't reset the daily limit.
create table public.lookup_spending (day date primary key, dollars numeric not null default 0 check (dollars >= 0));
alter table public.lookup_spending enable row level security;
revoke all on public.lookup_spending from public, anon, authenticated;
grant all on public.lookup_spending to service_role;

-- Adds what was just spent (or 0) and answers with today's total. A day is a day in New York.
create function public.service_spend(p_token text, p_dollars numeric default 0) returns numeric language plpgsql security definer set search_path = '' as $$
declare t numeric;
begin
  perform private.check_token(p_token);
  insert into public.lookup_spending as s (day, dollars) values ((now() at time zone 'America/New_York')::date, coalesce(p_dollars, 0))
    on conflict (day) do update set dollars = s.dollars + excluded.dollars returning s.dollars into t;
  return t;
end $$;
revoke all on function public.service_spend from public, anon, authenticated;
grant execute on function public.service_spend to anon, service_role;

-- As before, but a car that has stopped the service three times is given up on, not paid for again and again.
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
