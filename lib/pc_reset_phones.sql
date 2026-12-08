-- Phones cash: back up, then delete the OLD IMPORTED data only. ASCII only.
-- Run step 1 first, check the counts, then run step 2. Entries typed by hand in the app are kept.

-- ===== STEP 1: counts (read-only) =====
select
  (select count(*) from public.pc_entries) as all_entries,
  (select count(*) from public.pc_entries where imported) as imported_entries,
  (select count(*) from public.pc_entries where not imported and deleted_at is null) as hand_entries,
  (select count(*) from public.pc_accounts where deleted_at is null) as accounts;

-- ===== STEP 2: backup tables, then delete =====
create table if not exists public.pc_bak_entries_20261204 as select * from public.pc_entries;
create table if not exists public.pc_bak_accounts_20261204 as select * from public.pc_accounts;
create table if not exists public.pc_bak_log_20261204 as select * from public.pc_entry_log;
alter table public.pc_bak_entries_20261204 enable row level security;
alter table public.pc_bak_accounts_20261204 enable row level security;
alter table public.pc_bak_log_20261204 enable row level security;

delete from public.pc_entry_log where entry_id in (select id from public.pc_entries where imported);
delete from public.pc_entries where imported;
delete from public.pc_import_batches;

-- accounts left with no entries at all (old customers): soft delete so the new import recreates them clean
update public.pc_accounts a set deleted_at = now()
 where a.deleted_at is null and not a.is_default_counter
   and not exists (select 1 from public.pc_entries e where e.account_id = a.id or e.counter_id = a.id);

select
  (select count(*) from public.pc_entries) as entries_left,
  (select count(*) from public.pc_accounts where deleted_at is null) as accounts_left;
