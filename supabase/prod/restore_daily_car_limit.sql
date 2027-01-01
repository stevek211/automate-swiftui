-- PROD ONLY. Puts back the normal limits, 5 new cars and 10 engine lookups per person per day, after lift_daily_car_limit.sql.
-- Run by hand in prod's SQL editor before the App Store release.

create or replace function private.may_look_up(p_kind text) returns boolean language plpgsql set search_path = '' as $$
declare allowed integer := case p_kind when 'schedule' then 5 else 10 end; n integer;
begin
  if auth.uid() is null or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then
    raise exception 'sign in first' using errcode = '42501'; end if;
  insert into private.lookup_use as u (user_id, day, kind) values (auth.uid(), (now() at time zone 'America/New_York')::date, p_kind)
    on conflict (user_id, day, kind) do update set times = u.times + 1 where u.times < allowed returning u.times into n;
  return n is not null;
end $$;
