-- PROD ONLY. Adds lookup_times: how long each car took and what it cost, one row per try. No names or accounts.
-- Run once in prod's SQL editor. Only adds; the running lookup service is not affected and can stay on. Upload the new service afterwards.
-- Same as migrations/20270101090000_lookup_times.sql, plus the one car already read by the new service.
-- To take it back out: drop function public.service_timed; drop table public.lookup_times;
begin;
set local lock_timeout = '5s';

create table public.lookup_times (
  id bigint generated always as identity primary key,
  finished_at timestamptz not null default now(),
  car text not null,                     -- "2018 Mazda CX-5 2.5L 4-cylinder"
  result text not null,                  -- where the schedule came from (carmaker, neighbor_year, dealers, none), or why it wasn't saved
  waited_seconds integer,                -- from asking to saved, including time in line and earlier tries
  reading_seconds integer,               -- this try only
  dollars numeric(8, 4),
  main_services integer, more_items integer,
  reread boolean not null default false, -- true: a saved car read again, so nobody was waiting
  attempt integer,
  requested_at timestamptz, car_key text not null
);
alter table public.lookup_times enable row level security;
revoke all on public.lookup_times from public, anon, authenticated;
grant all on public.lookup_times to service_role;

create function public.service_timed(p_token text, p_key text, p_car text, p_result text, p_requested_at timestamptz, p_seconds numeric,
  p_dollars numeric, p_main integer default null, p_more integer default null, p_reread boolean default false, p_attempt integer default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.lookup_times;
begin
  perform private.check_token(p_token);
  insert into public.lookup_times (car, result, waited_seconds, reading_seconds, dollars, main_services, more_items, reread, attempt, requested_at, car_key)
    values (p_car, p_result, extract(epoch from now() - p_requested_at)::integer, round(p_seconds)::integer, p_dollars, p_main, p_more,
      coalesce(p_reread, false), p_attempt, p_requested_at, p_key) returning * into r;
  return to_jsonb(r);
end $$;
revoke all on function public.service_timed from public, anon, authenticated;
grant execute on function public.service_timed to anon;

-- Copied from the log. How long it waited in line wasn't written down.
insert into public.lookup_times (finished_at, car, result, reading_seconds, dollars, main_services, more_items, car_key)
  values ('2027-01-01 09:18:34+00', '2018 Mazda CX-5 2.5L 4-cylinder', 'carmaker', 159, 0.47, 8, 41, '2018-mazda-cx-5-2-5l-4-cylinder');

commit;
