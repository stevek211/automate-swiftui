-- Gives every saved car with an engine an oil change mileage. Changes only the oil entry of cars that have none.
-- Safe to run twice: the second time finds nothing to change. At the end it lists every saved car and its oil mileage.
begin;

update public.car_schedules c
set services = jsonb_set(c.services, '{engine_oil}', coalesce(c.services -> 'engine_oil', '{}') || case
    -- checked in these cars' own guides
    when c.car_key ~ '^(2020-chevrolet-silverado-1500|2019-cadillac-xt5)-' and c.source = 'carmaker' then
      '{"due": "miles", "first_miles": 7500, "every_miles": 7500, "status": "from_guide", "basis": "guide_check", "dashboard_reminder": true}'::jsonb
    when c.car_key ~ '^2020-bmw-x1-' and c.source = 'carmaker' then
      '{"due": "miles", "first_miles": 10000, "every_miles": 10000, "status": "estimate", "basis": "guide_math", "dashboard_reminder": true}'::jsonb
    -- the guide leaves it to the dashboard: a typical mileage, and the app says so
    when c.services -> 'engine_oil' ->> 'due' = 'dashboard_reminder' then
      '{"due": "miles", "first_miles": 7500, "every_miles": 7500, "status": "typical", "basis": "typical", "dashboard_reminder": true}'::jsonb
    else
      '{"due": "miles", "first_miles": 5000, "every_miles": 5000, "status": "typical", "basis": "typical"}'::jsonb
  end)
where c.source <> 'none' and c.engine !~* '^\s*electric'
  and coalesce(c.services -> 'engine_oil' ->> 'due', '') <> 'miles';

commit;

select year, make, model, engine, source, services -> 'engine_oil' ->> 'every_miles' as oil_every_miles,
       case when services -> 'engine_oil' ->> 'every_miles' is null then 'none (electric or no schedule)' else coalesce(services -> 'engine_oil' ->> 'basis', 'stated by the source') end as where_from
from public.car_schedules order by make, model, year;
