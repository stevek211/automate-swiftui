-- PROD ONLY. Takes add_car_lookups.sql back out. This deletes every saved car schedule: copy car_schedules first.
-- Leaves cached_recommendations closed; to open it again: grant select, insert, update on public.cached_recommendations to anon, authenticated;

begin;
set local lock_timeout = '5s';
drop function public.request_schedule, public.request_engines,
  public.service_beat, public.service_next, public.service_save, public.service_not_saved, public.service_save_engines, public.service_spend;
drop table public.car_schedules, public.schedule_requests, public.engine_options, public.lookup_service, public.lookup_spending;
drop schema private cascade;
commit;
