-- part49: new password rule: English letters or digits only, at least 5 characters. ASCII only.
-- Patches every function in schema public that checks the old rule, using its LIVE definition.
-- Safe to re-run. Existing passwords are not touched.

do $$
declare
  r record;
  v_def text;
  v_new text;
  v_cnt integer := 0;
begin
  for r in
    select p.oid, p.proname
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.prokind = 'f'
       and p.prosrc like '%password must be%'
  loop
    v_def := pg_get_functiondef(r.oid);
    v_new := regexp_replace(v_def, '''\^\[A-Za-z\]\{2\}[^'']*''', '''^[A-Za-z0-9]{5,}$''', 'g');
    v_new := regexp_replace(v_new, 'password must be [^'']*', 'password must be at least 5 letters or digits', 'g');
    if v_new <> v_def then
      execute v_new;
      v_cnt := v_cnt + 1;
      raise notice 'patched: %', r.proname;
    else
      raise notice 'NOT patched (check manually): %', r.proname;
    end if;
  end loop;
  raise notice 'functions patched: %', v_cnt;
end $$;

-- check: this should return no rows
select p.proname
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.prosrc like '%{2}[0-9]%';

notify pgrst, 'reload schema';
