-- PROD, read only. Run before and after add_full_guide_items.sql. Before: "state" says not added yet. After: every row says ok.
with cols as (select count(*) n from information_schema.columns where table_schema = 'public'
    and (table_name, column_name) in (('car_schedules', 'items'), ('car_schedules', 'format'), ('schedule_requests', 'reread'))),
saves as (select p.oid, p.pronargs from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'service_save'),
checks(n, what, passed, detail) as (
  select 1, 'The full list has a place to be saved', n = 3, case n when 0 then 'not added yet' when 3 then 'added' else 'only part of it: stop and ask' end from cols
  union all select 2, 'The reader has one way to save', count(*) = 1 and bool_and(pronargs = 8), count(*) || ' found' from saves
  union all select 3, 'Only the reader''s key can save', bool_and(has_function_privilege('anon', oid, 'execute') and not has_function_privilege('authenticated', oid, 'execute')), '' from saves
  union all select 4, 'Asking for a car still needs sign-in', bool_and(has_function_privilege('authenticated', oid, 'execute') and not has_function_privilege('anon', oid, 'execute')), ''
    from pg_proc where pronamespace = 'public'::regnamespace and proname = 'request_schedule'
  union all select 5, 'Saved cars (write this number down; it must not go down)', count(*) > 0, count(*)::text from public.car_schedules
  union all select 6, 'The reader is switched off', coalesce(max(seen_at) < now() - interval '90 seconds', true),
    coalesce('last seen ' || to_char(max(seen_at) at time zone 'America/Los_Angeles', 'Mon DD HH24:MI') || ' Pacific', 'never seen') from public.lookup_service
)
select n, what, case when passed then 'ok' when n <= 2 and (select n from cols) = 0 then 'not yet' else 'PROBLEM' end as result, detail from checks order by n;
