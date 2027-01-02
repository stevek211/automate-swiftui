-- Read only. Why did new cars have to wait? Run each part on its own in the SQL editor.

-- 1. Is the service running, and is it paused? paused = 'daily_limit' means the day's budget ran out.
select seen_at, now() - seen_at as since_last_seen, paused from public.lookup_service;

-- 2. What each day cost, and how much of it was for saved cars read again (nobody was waiting for those). Days are New York days.
select d.day, round(d.dollars, 2) as spent, round(coalesce(sum(t.dollars) filter (where not t.reread), 0), 2) as new_cars,
  round(coalesce(sum(t.dollars) filter (where t.reread), 0), 2) as saved_cars_read_again,
  count(t.id) filter (where not t.reread) as new_car_tries, count(t.id) filter (where t.reread) as read_again_tries
from public.lookup_spending d left join public.lookup_times t on (t.finished_at at time zone 'America/New_York')::date = d.day
group by d.day, d.dollars order by d.day desc limit 14;

-- 3. Who is still in line.
select year, make, model, engine, status, reason, attempts, reread, requested_at from public.schedule_requests order by reread, requested_at;
