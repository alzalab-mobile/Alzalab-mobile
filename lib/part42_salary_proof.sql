-- part42: installments leave the account statement; month-end salary proof is a debit entry. ASCII only.
-- Run AFTER part41. Safe to re-run.

do $$
declare c record;
begin
  for c in select con.conname from pg_constraint con
            where con.conrelid = 'public.staff_entries'::regclass
              and con.contype = 'c'
              and pg_get_constraintdef(con.oid) ilike '%kind%' loop
    execute format('alter table public.staff_entries drop constraint %I', c.conname);
  end loop;
end $$;
alter table public.staff_entries add constraint staff_entries_kind_check
  check (kind in ('bonus', 'penalty', 'installment',
                  'journal_debit', 'journal_credit', 'salary_part', 'salary_proof'));

-- account statement: installment and salary_part do NOT appear; salary_proof is debit
drop function if exists public.staff_account(uuid);
create or replace function public.staff_account(p_emp uuid default null)
returns table (
  o_id uuid, o_src text, o_kind text, o_wallet text, o_note text,
  o_debit numeric, o_credit numeric, o_at timestamptz, o_date date,
  o_by text, o_voided boolean)
language plpgsql stable security definer set search_path = public as $$
declare v_emp uuid := coalesce(p_emp, auth.uid());
begin
  if v_emp <> auth.uid()
     and not (public.has_perm(auth.uid(), 'view_others_statements')
              or public.has_perm(auth.uid(), 'entries_view_all')) then
    raise exception 'not allowed';
  end if;
  return query
    select l.id, 'ledger'::text, l.kind::text, l.wallet::text, l.note::text,
           l.amount::numeric, 0::numeric, l.created_at,
           (l.created_at at time zone 'Asia/Aden')::date, ''::text, false
      from public.ledger_entries l
     where l.employee_id = v_emp
    union all
    select s.id, 'entry'::text, s.kind, null::text, s.note,
           case when s.kind in ('penalty', 'journal_debit', 'salary_proof') then s.amount else 0::numeric end,
           case when s.kind in ('penalty', 'journal_debit', 'salary_proof') then 0::numeric else s.amount end,
           s.created_at, s.entry_date, s.created_by_name, (s.voided_at is not null)
      from public.staff_entries s
     where s.employee_id = v_emp
       and s.kind not in ('installment', 'salary_part')
     order by 8 desc
     limit 3000;
end $$;
revoke all on function public.staff_account(uuid) from public, anon;
grant execute on function public.staff_account(uuid) to authenticated;

-- month-end salary proof (debit). Idempotent via staff_sched_done key emp:YYYY-MM:P
create or replace function public.staff_salary_proof_run() returns integer
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_start date; v_today date := (now() at time zone 'Asia/Aden')::date;
  m date; r record; v_last date; v_sal numeric; v_key text; v_eid uuid;
  v_ins integer; v_cnt integer := 0;
begin
  if auth.uid() is null then return 0; end if;
  select s.start_date into v_start from public.staff_sched_settings s where s.id = 1;
  if v_start is null then return 0; end if;
  for m in select g::date from generate_series(
             date_trunc('month', v_today - interval '1 month')::date,
             date_trunc('month', v_today)::date, interval '1 month') g loop
    v_last := (m + interval '1 month' - interval '1 day')::date;
    if v_last > v_today or v_last < v_start then continue; end if;
    for r in select pr.id from public.profiles pr
              where pr.active and pr.deleted_at is null loop
      v_sal := public.staff_salary_of(r.id, m);
      if v_sal is null or v_sal <= 0 then continue; end if;
      v_key := r.id::text || ':' || to_char(m, 'YYYY-MM') || ':P';
      insert into public.staff_sched_done (key, employee_id, month, idx, amount)
      values (v_key, r.id, m, 0, v_sal)
      on conflict (key) do nothing;
      get diagnostics v_ins = row_count;
      if v_ins = 0 then continue; end if;
      insert into public.staff_entries
        (employee_id, kind, amount, note, entry_date, created_by_name)
      values (r.id, 'salary_proof', v_sal,
              U&'\0625\062B\0628\0627\062A \0631\0627\062A\0628 ' || to_char(m, 'YYYY-MM'),
              v_last, U&'\062A\0644\0642\0627\0626\064A')
      returning id into v_eid;
      update public.staff_sched_done set entry_id = v_eid where key = v_key;
      v_cnt := v_cnt + 1;
    end loop;
  end loop;
  return v_cnt;
end $$;
revoke all on function public.staff_salary_proof_run() from public, anon;
grant execute on function public.staff_salary_proof_run() to authenticated;

notify pgrst, 'reload schema';
