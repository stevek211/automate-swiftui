-- PROD, read only. One row holding a copy of every saved car schedule and waiting request. Use Export > Download CSV, and keep the file out of this folder.
select now() as taken_at, (select count(*) from public.car_schedules) as saved_cars,
  json_build_object('car_schedules', (select coalesce(json_agg(t), '[]') from public.car_schedules t),
    'schedule_requests', (select coalesce(json_agg(t), '[]') from public.schedule_requests t))::text as data;
