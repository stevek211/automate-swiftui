-- Read only. Every car's time and cost, newest first.
select to_char(finished_at at time zone 'America/Los_Angeles', 'Mon DD HH24:MI') as finished_pacific, car, result,
  waited_seconds, reading_seconds, dollars, main_services, more_items, reread from public.lookup_times order by finished_at desc;
