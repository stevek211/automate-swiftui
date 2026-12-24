-- PROD, read only. One row holding a copy of the app's data. Use Export > Download CSV, and keep the file out of this folder: it is private.
-- Not included: sign-in accounts (auth.users) and the Toyota schedules, which are also in dev.
select now() as taken_at,
  (select count(*) from public.profiles) as profiles, (select count(*) from public.vehicles) as vehicles,
  (select count(*) from public.service_logs) as service_logs, (select count(*) from public.maintenance_items) as maintenance_items,
  (select count(*) from public.cached_recommendations) as cached_recommendations,
  json_build_object(
    'profiles', (select coalesce(json_agg(t), '[]') from public.profiles t),
    'vehicles', (select coalesce(json_agg(t), '[]') from public.vehicles t),
    'service_logs', (select coalesce(json_agg(t), '[]') from public.service_logs t),
    'maintenance_items', (select coalesce(json_agg(t), '[]') from public.maintenance_items t),
    'cached_recommendations', (select coalesce(json_agg(t), '[]') from public.cached_recommendations t)
  )::text as data;
