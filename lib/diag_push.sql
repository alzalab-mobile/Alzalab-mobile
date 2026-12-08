-- diagnostics for push (read-only). Run each block in Supabase SQL Editor and send me the results.

-- 1) config present? (do not send me the secret value)
select key, case when key in ('secret','anon_key') then '***' else value end as value from public.push_config;

-- 2) device tokens per user
select p.full_name, count(d.token) as tokens, max(d.updated_at) as last_update
from public.profiles p left join public.device_tokens d on d.user_id = p.id
where p.active and p.deleted_at is null group by p.full_name order by 1;

-- 3) last responses of the Edge Function calls (status 200 = ok)
select id, status_code, left(content::text, 300) as body, error_msg, created
from net._http_response order by created desc limit 15;

-- 4) triggers on requests / messages still exist?
select tgname, tgenabled from pg_trigger
where tgrelid in ('public.expense_requests'::regclass, 'public.messages'::regclass) and not tgisinternal;
