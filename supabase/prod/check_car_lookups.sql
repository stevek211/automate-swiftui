-- PROD, read only. Run after add_car_lookups.sql: every row should say ok.
with new_tables(t) as (values ('public.car_schedules'), ('public.schedule_requests'), ('public.engine_options'), ('public.lookup_service'), ('public.lookup_spending'), ('private.service_token'), ('private.lookup_use')),
fns as (select p.oid, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace),
checks(n, what, passed, detail) as (
  select 1, 'All 7 new tables are there', count(to_regclass(t)) = 7, count(to_regclass(t)) || ' of 7' from new_tables
  union all select 2, 'New tables are protected', count(*) = 7 and bool_and(c.relrowsecurity), count(*) filter (where c.relrowsecurity) || ' of 7'
    from new_tables join pg_class c on c.oid = to_regclass(t)
  union all select 3, 'The public key cannot open the new tables or the old one', not bool_or(has_table_privilege(r, c.oid, 'select, insert, update, delete')), ''
    from (select t from new_tables union all select 'public.cached_recommendations') x join pg_class c on c.oid = to_regclass(t), unnest(array['anon', 'authenticated']) r
  union all select 4, 'Asking for a car needs sign-in', count(*) = 2 and bool_and(has_function_privilege('authenticated', oid, 'execute') and not has_function_privilege('anon', oid, 'execute')), count(*) || ' of 2'
    from fns where proname in ('request_schedule', 'request_engines')
  union all select 5, 'The lookup service functions are there', count(*) = 6 and bool_and(has_function_privilege('anon', oid, 'execute')), count(*) || ' of 6' from fns where proname like 'service\_%'
  union all select 6, 'Profiles kept (138 or more)', count(*) >= 138, count(*)::text from public.profiles
  union all select 7, 'Vehicles kept (82 or more)', count(*) >= 82, count(*)::text from public.vehicles
  union all select 8, 'Service logs kept (51 or more)', count(*) >= 51, count(*)::text from public.service_logs
  union all select 9, 'Toyota schedules kept (244)', count(*) = 244, count(*)::text from public.oem_maintenance_schedules
  union all select 10, 'Privacy rules for people''s data unchanged (21)', count(*) = 21, count(*)::text from pg_policies where schemaname = 'public'
)
select n, what, case when passed then 'ok' else 'PROBLEM' end as result, detail from checks order by n;
