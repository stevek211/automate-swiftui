-- Lets backup remember which receipt belongs to which service ("View receipt" on the Cost tab).
-- Only adds one empty column. Safe to run twice. On prod, run it right after 20261224110000_user_backup.sql
-- and BEFORE a build that sends it is released: without the column every service save is refused.
-- No foreign key on purpose: a service can be saved before its receipt, and outlives a deleted one.

begin;
set local lock_timeout = '5s';  -- give up rather than make the app wait
alter table public.service_logs add column if not exists receipt_document_id uuid;
commit;

notify pgrst, 'reload schema';
