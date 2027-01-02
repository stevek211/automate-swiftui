-- Which Sentry problems Claude has been asked to fix, so one problem starts one session and a bad day can't start dozens.
-- Only the sentry-fix Edge Function uses this (service_role). Adds new things only, so prod can run this same file by hand.
create table public.alert_fixes (
  issue_id text primary key,
  asked_at timestamptz not null default now(),
  session_url text
);
alter table public.alert_fixes enable row level security;
revoke all on public.alert_fixes from public, anon, authenticated;
grant all on public.alert_fixes to service_role;

-- 'ok' (go ahead), 'already_asked' in the last 3 days, or 'daily_limit'. After 3 days the problem has come back, so it's worth another try.
create function public.alert_fix_claim(p_issue text, p_most integer default 5) returns text
language plpgsql security definer set search_path = '' as $$
begin
  lock table public.alert_fixes in share row exclusive mode;   -- one at a time, so alerts arriving together can't both go ahead
  if exists (select 1 from public.alert_fixes where issue_id = p_issue and asked_at > now() - interval '3 days') then return 'already_asked'; end if;
  if (select count(*) from public.alert_fixes where asked_at > now() - interval '1 day') >= p_most then return 'daily_limit'; end if;
  insert into public.alert_fixes (issue_id) values (p_issue)
    on conflict (issue_id) do update set asked_at = now(), session_url = null;
  return 'ok';
end $$;
revoke all on function public.alert_fix_claim from public, anon, authenticated;
grant execute on function public.alert_fix_claim to service_role;
