-- Honda and Acura guides leave timing to the dashboard, so saved cars had almost no mileages. This adds what dealers
-- usually say (a mileage where most agree, else the range they give), the same as find_schedule.py does for new cars.
-- Changes only Honda and Acura, and only services the guide leaves to the dashboard. Safe to run twice.
-- At the end it lists every saved Honda and Acura.
begin;

with estimates (service, adds) as (values
  ('engine_oil',         '{"due": "miles", "first_miles": 7500, "every_miles": 7500, "status": "typical", "basis": "typical", "dashboard_reminder": true, "range_miles": [5000, 10000]}'::jsonb),
  ('tire_rotation',      '{"due": "miles", "first_miles": 7500, "every_miles": 7500, "status": "typical", "basis": "typical", "dashboard_reminder": true}'),
  ('engine_air_filter',  '{"due": "miles", "first_miles": 30000, "every_miles": 30000, "status": "typical", "basis": "typical", "dashboard_reminder": true}'),
  ('spark_plugs',        '{"due": "miles", "first_miles": 100000, "every_miles": 100000, "status": "typical", "basis": "typical", "dashboard_reminder": true}'),
  ('coolant',            '{"due": "miles", "first_miles": 120000, "every_miles": 120000, "one_time": true, "status": "typical", "basis": "typical", "dashboard_reminder": true, "range_miles": [50000, 60000]}'),
  ('transmission_fluid', '{"range_miles": [30000, 90000]}'),
  ('cabin_filter',       '{"range_miles": [15000, 30000]}'),
  ('brake_inspection',   '{"range_miles": [5000, 20000]}'),
  ('drive_belt',         '{"range_miles": [15000, 100000]}'),
  ('differential_fluid', '{"range_miles": [15000, 60000]}'),
  ('timing_belt',        '{"range_miles": [100000, 105000]}')
), changed as (
  select c.car_key, jsonb_object_agg(s.key, s.value || e.adds) as services
  from public.car_schedules c
  cross join lateral jsonb_each(c.services) s
  join estimates e on e.service = s.key
  where c.make in ('Honda', 'Acura') and c.engine !~* '^\s*electric'
    and (s.value ->> 'due' = 'dashboard_reminder' or (s.value ->> 'basis' = 'typical' and s.value ->> 'dashboard_reminder' = 'true'))
    and (s.key <> 'timing_belt' or c.engine ~* '\yV-?6\y|\y6[- ]cyl')
    and not s.value @> e.adds
  group by c.car_key
)
update public.car_schedules c set services = c.services || changed.services
from changed where c.car_key = changed.car_key;

commit;

select year, make, model, engine, source,
       (select string_agg(s.key || ' ' || (s.value ->> 'every_miles'), ', ' order by s.key) from jsonb_each(services) s where s.value ->> 'due' = 'miles') as mileages,
       (select string_agg(s.key || ' ' || (s.value ->> 'range_miles'), ', ' order by s.key) from jsonb_each(services) s where s.value ->> 'due' = 'dashboard_reminder') as left_to_dashboard
from public.car_schedules where make in ('Honda', 'Acura') order by make, model, year;
