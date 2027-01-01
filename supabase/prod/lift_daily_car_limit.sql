-- PROD ONLY, TEMPORARY, for TestFlight testing. Lets each person add 1,000 new cars a day instead of 5. Run by hand in prod's SQL editor.
-- It works right away, with no new build. Signing in is still required, and the lookup service's daily dollar limit still applies.
-- BEFORE THE APP STORE RELEASE: run restore_daily_car_limit.sql.

create or replace function private.may_look_up(p_kind text) returns boolean language plpgsql set search_path = '' as $$
declare allowed integer := case p_kind when 'schedule' then 1000 else 1000 end; n integer;
begin
  if auth.uid() is null or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then
    raise exception 'sign in first' using errcode = '42501'; end if;
  insert into private.lookup_use as u (user_id, day, kind) values (auth.uid(), (now() at time zone 'America/New_York')::date, p_kind)
    on conflict (user_id, day, kind) do update set times = u.times + 1 where u.times < allowed returning u.times into n;
  return n is not null;
end $$;
