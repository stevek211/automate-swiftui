-- Reading receipts with OpenAI: the off switch, the limits, and what it costs.
-- Only the receipt-read Edge Function reads or writes here (service_role). Nothing from a receipt is ever kept.
-- Adds new things only, so prod can run this same file by hand.

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

-- The switches. Change them here and they apply to the next receipt, no deploy or app release needed:
--   update receipt_read_settings set enabled = true;
create table public.receipt_read_settings (
  only_row boolean primary key default true check (only_row),
  enabled boolean not null default false,             -- false: the app reads receipts on the phone instead
  daily_dollars numeric not null default 5,           -- everyone together, per New York day
  reads_per_person integer not null default 20        -- per New York day
);
insert into public.receipt_read_settings default values;

create table public.receipt_read_days (
  day date primary key, reads integer not null default 0, failed integer not null default 0, dollars numeric not null default 0
);
-- How many receipts someone has had read today. Older days are cleared the next time they scan.
create table private.receipt_read_use (
  user_id uuid not null references auth.users (id) on delete cascade, day date not null,
  times integer not null default 0, primary key (user_id, day)
);

alter table public.receipt_read_settings enable row level security;
alter table public.receipt_read_days enable row level security;
alter table private.receipt_read_use enable row level security;
revoke all on public.receipt_read_settings, public.receipt_read_days from public, anon, authenticated;
grant all on public.receipt_read_settings, public.receipt_read_days to service_role;

create function private.receipt_read_today() returns date language sql stable set search_path = '' as
  $$ select (now() at time zone 'America/New_York')::date $$;

-- May this person have a receipt read now? If so, sets the money aside before any is spent, so a burst of
-- requests can't slip past the limit together. Answers 'ok' or why not.
create function public.receipt_read_reserve(p_user uuid, p_dollars numeric) returns text
language plpgsql security definer set search_path = '' as $$
declare s public.receipt_read_settings; d date := private.receipt_read_today(); spent numeric; n integer;
begin
  select * into s from public.receipt_read_settings;
  if s.enabled is not true then return 'disabled'; end if;
  insert into public.receipt_read_days (day) values (d) on conflict do nothing;
  select dollars into spent from public.receipt_read_days where day = d for update;
  if spent + p_dollars > s.daily_dollars then return 'daily_limit'; end if;
  delete from private.receipt_read_use where user_id = p_user and day < d;
  insert into private.receipt_read_use (user_id, day) values (p_user, d) on conflict do nothing;
  update private.receipt_read_use set times = times + 1
    where user_id = p_user and day = d and times < s.reads_per_person returning times into n;
  if n is null then return 'person_limit'; end if;
  update public.receipt_read_days set dollars = dollars + p_dollars where day = d;
  return 'ok';
end $$;

-- Corrects a reservation to what it really cost, and counts the read.
create function public.receipt_read_settle(p_reserved numeric, p_actual numeric, p_failed boolean) returns void
language sql security definer set search_path = '' as $$
  insert into public.receipt_read_days as t (day, reads, failed, dollars)
    values (private.receipt_read_today(), (not p_failed)::int, p_failed::int, greatest(p_actual - p_reserved, 0))
  on conflict (day) do update set reads = t.reads + excluded.reads, failed = t.failed + excluded.failed,
    dollars = greatest(t.dollars + p_actual - p_reserved, 0) $$;

revoke all on function public.receipt_read_reserve, public.receipt_read_settle, private.receipt_read_today from public, anon, authenticated;
grant execute on function public.receipt_read_reserve, public.receipt_read_settle to service_role;
