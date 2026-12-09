-- part52: Tasks Scheduling Module (Daily Routine, Scheduled Tasks with Reminders, Manager Directives & Replies)
-- Run in Supabase SQL Editor. Safe to re-run (idempotent).

create extension if not exists pgcrypto;

-- 1) Permissions table for Tasks Module (tasks_view, tasks_assign)
create table if not exists public.task_permissions (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  can_view boolean,
  can_assign boolean,
  updated_at timestamptz not null default now()
);

alter table public.task_permissions enable row level security;

create or replace function public.can_task_view(p_uid uuid default auth.uid())
returns boolean
language plpgsql stable security definer set search_path = public as $$
declare
  v_role text;
  v_active boolean;
  v_del timestamptz;
  v_val boolean;
begin
  if p_uid is null then return false; end if;
  select role, active, deleted_at into v_role, v_active, v_del
    from public.profiles where id = p_uid;
  if v_role is null or coalesce(v_active, false) = false or v_del is not null then
    return false;
  end if;
  if v_role = 'manager' then return true; end if;
  select can_view into v_val from public.task_permissions where user_id = p_uid;
  return coalesce(v_val, true);
end $$;

create or replace function public.can_task_assign(p_uid uuid default auth.uid())
returns boolean
language plpgsql stable security definer set search_path = public as $$
declare
  v_role text;
  v_active boolean;
  v_del timestamptz;
  v_val boolean;
begin
  if p_uid is null then return false; end if;
  select role, active, deleted_at into v_role, v_active, v_del
    from public.profiles where id = p_uid;
  if v_role is null or coalesce(v_active, false) = false or v_del is not null then
    return false;
  end if;
  if v_role = 'manager' then return true; end if;
  select can_assign into v_val from public.task_permissions where user_id = p_uid;
  return coalesce(v_val, v_role = 'deputy');
end $$;

revoke all on function public.can_task_view(uuid) from public, anon;
grant execute on function public.can_task_view(uuid) to authenticated;
revoke all on function public.can_task_assign(uuid) from public, anon;
grant execute on function public.can_task_assign(uuid) to authenticated;

create or replace function public.tasks_my_access()
returns table (perm text, allowed boolean)
language plpgsql stable security definer set search_path = public as $$
begin
  return query
    select 'tasks_view'::text, public.can_task_view(auth.uid())
    union all
    select 'tasks_assign'::text, public.can_task_assign(auth.uid());
end $$;

revoke all on function public.tasks_my_access() from public, anon;
grant execute on function public.tasks_my_access() to authenticated;

create or replace function public.tasks_user_access_of(p_user uuid)
returns table (perm text, allowed boolean, is_default boolean)
language plpgsql stable security definer set search_path = public as $$
declare
  v_me_role text;
  v_target_role text;
  v_cv boolean;
  v_ca boolean;
begin
  select role into v_me_role from public.profiles where id = auth.uid();
  if coalesce(v_me_role, '') <> 'manager' and not public.has_perm(auth.uid(), 'manage_users') then
    raise exception 'not allowed';
  end if;
  select role into v_target_role from public.profiles where id = p_user;
  select can_view, can_assign into v_cv, v_ca
    from public.task_permissions where user_id = p_user;
  return query
    select 'tasks_view'::text, coalesce(v_cv, true), (v_cv is null)
    union all
    select 'tasks_assign'::text, coalesce(v_ca, v_target_role in ('manager','deputy')), (v_ca is null);
end $$;

revoke all on function public.tasks_user_access_of(uuid) from public, anon;
grant execute on function public.tasks_user_access_of(uuid) to authenticated;

create or replace function public.tasks_set_access(p_users uuid[], p_perm text, p_allowed boolean)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_me_role text;
  v_u uuid;
begin
  select role into v_me_role from public.profiles where id = auth.uid();
  if coalesce(v_me_role, '') <> 'manager' and not public.has_perm(auth.uid(), 'manage_users') then
    raise exception 'not allowed';
  end if;
  if p_perm not in ('tasks_view', 'tasks_assign') then
    raise exception 'invalid permission';
  end if;
  foreach v_u in array coalesce(p_users, '{}'::uuid[]) loop
    insert into public.task_permissions (user_id, can_view, can_assign, updated_at)
    values (
      v_u,
      case when p_perm = 'tasks_view' then p_allowed else null end,
      case when p_perm = 'tasks_assign' then p_allowed else null end,
      now()
    )
    on conflict (user_id) do update set
      can_view = case when p_perm = 'tasks_view' then p_allowed else public.task_permissions.can_view end,
      can_assign = case when p_perm = 'tasks_assign' then p_allowed else public.task_permissions.can_assign end,
      updated_at = now();
  end loop;
end $$;

revoke all on function public.tasks_set_access(uuid[], text, boolean) from public, anon;
grant execute on function public.tasks_set_access(uuid[], text, boolean) to authenticated;

-- 2) Tab 1: Daily Routine Items & Daily Snapshot Logs
create table if not exists public.daily_routine_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  title text not null,
  details text not null default '',
  sort_order integer not null default 0,
  active boolean not null default true,
  deleted_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_daily_routine_items_user
  on public.daily_routine_items (user_id, active) where deleted_at is null;

create table if not exists public.daily_routine_logs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  routine_id uuid references public.daily_routine_items(id) on delete set null,
  task_date date not null,
  title_snapshot text not null,
  details_snapshot text not null default '',
  status text not null default 'pending' check (status in ('pending','done','skipped')),
  note text not null default '',
  done_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, routine_id, task_date)
);

create index if not exists idx_daily_routine_logs_user_date
  on public.daily_routine_logs (user_id, task_date desc);

alter table public.daily_routine_items enable row level security;
alter table public.daily_routine_logs enable row level security;

drop policy if exists daily_items_own on public.daily_routine_items;
create policy daily_items_own on public.daily_routine_items
  for all to authenticated
  using (user_id = auth.uid() and public.can_task_view(auth.uid()))
  with check (user_id = auth.uid() and public.can_task_view(auth.uid()));

drop policy if exists daily_logs_own on public.daily_routine_logs;
create policy daily_logs_own on public.daily_routine_logs
  for all to authenticated
  using (user_id = auth.uid() and public.can_task_view(auth.uid()))
  with check (user_id = auth.uid() and public.can_task_view(auth.uid()));

create or replace function public.tasks_daily_for_date(p_date date default null)
returns table (
  log_id uuid,
  routine_id uuid,
  task_date date,
  title text,
  details text,
  status text,
  note text,
  done_at timestamptz,
  item_active boolean,
  item_deleted boolean
)
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  v_today date := (now() at time zone 'Asia/Aden')::date;
  v_target date := coalesce(p_date, v_today);
begin
  if not public.can_task_view(v_uid) then
    raise exception 'not allowed';
  end if;

  if v_target = v_today then
    insert into public.daily_routine_logs (user_id, routine_id, task_date, title_snapshot, details_snapshot, status)
    select i.user_id, i.id, v_today, i.title, i.details, 'pending'
      from public.daily_routine_items i
     where i.user_id = v_uid
       and i.active = true
       and i.deleted_at is null
    on conflict (user_id, routine_id, task_date) do nothing;
  end if;

  return query
    select l.id,
           l.routine_id,
           l.task_date,
           l.title_snapshot,
           l.details_snapshot,
           l.status,
           l.note,
           l.done_at,
           coalesce(i.active, false),
           (i.id is null or i.deleted_at is not null)
      from public.daily_routine_logs l
      left join public.daily_routine_items i on i.id = l.routine_id
     where l.user_id = v_uid
       and l.task_date = v_target
     order by coalesce(i.sort_order, 999999), l.created_at;
end $$;

revoke all on function public.tasks_daily_for_date(date) from public, anon;
grant execute on function public.tasks_daily_for_date(date) to authenticated;

create or replace function public.tasks_daily_item_save(
  p_id uuid default null,
  p_title text default '',
  p_details text default '',
  p_active boolean default true
)
returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  v_today date := (now() at time zone 'Asia/Aden')::date;
  v_title text := trim(coalesce(p_title, ''));
  v_details text := trim(coalesce(p_details, ''));
  v_id uuid := p_id;
begin
  if not public.can_task_view(v_uid) then raise exception 'not allowed'; end if;
  if v_title = '' then raise exception 'name required'; end if;

  if v_id is null then
    insert into public.daily_routine_items (user_id, title, details, active)
    values (v_uid, v_title, v_details, coalesce(p_active, true))
    returning id into v_id;

    if coalesce(p_active, true) then
      insert into public.daily_routine_logs (user_id, routine_id, task_date, title_snapshot, details_snapshot, status)
      values (v_uid, v_id, v_today, v_title, v_details, 'pending')
      on conflict (user_id, routine_id, task_date) do nothing;
    end if;
  else
    update public.daily_routine_items
       set title = v_title,
           details = v_details,
           active = coalesce(p_active, active),
           updated_at = now()
     where id = v_id and user_id = v_uid and deleted_at is null;
    if not found then raise exception 'report not found'; end if;

    -- Keep past days frozen; only sync today's log snapshot text
    update public.daily_routine_logs
       set title_snapshot = v_title,
           details_snapshot = v_details,
           updated_at = now()
     where user_id = v_uid and routine_id = v_id and task_date = v_today;

    if coalesce(p_active, true) then
      insert into public.daily_routine_logs (user_id, routine_id, task_date, title_snapshot, details_snapshot, status)
      values (v_uid, v_id, v_today, v_title, v_details, 'pending')
      on conflict (user_id, routine_id, task_date) do nothing;
    end if;
  end if;

  return v_id;
end $$;

revoke all on function public.tasks_daily_item_save(uuid, text, text, boolean) from public, anon;
grant execute on function public.tasks_daily_item_save(uuid, text, text, boolean) to authenticated;

create or replace function public.tasks_daily_item_delete(p_id uuid)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  v_today date := (now() at time zone 'Asia/Aden')::date;
begin
  if not public.can_task_view(v_uid) then raise exception 'not allowed'; end if;
  update public.daily_routine_items
     set deleted_at = now(), active = false, updated_at = now()
   where id = p_id and user_id = v_uid and deleted_at is null;
  -- Remove today's untouched pending log if deleted today, while keeping historical logs untouched
  delete from public.daily_routine_logs
   where user_id = v_uid and routine_id = p_id and task_date = v_today and status = 'pending' and note = '';
end $$;

revoke all on function public.tasks_daily_item_delete(uuid) from public, anon;
grant execute on function public.tasks_daily_item_delete(uuid) to authenticated;

create or replace function public.tasks_daily_log_set(
  p_log_id uuid,
  p_status text,
  p_note text default null
)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
begin
  if not public.can_task_view(v_uid) then raise exception 'not allowed'; end if;
  if p_status not in ('pending', 'done', 'skipped') then
    raise exception 'invalid status';
  end if;
  update public.daily_routine_logs
     set status = p_status,
         note = coalesce(p_note, note),
         done_at = case when p_status = 'done' then coalesce(done_at, now()) else null end,
         updated_at = now()
   where id = p_log_id and user_id = v_uid;
  if not found then raise exception 'report not found'; end if;
end $$;

revoke all on function public.tasks_daily_log_set(uuid, text, text) from public, anon;
grant execute on function public.tasks_daily_log_set(uuid, text, text) to authenticated;

create or replace function public.tasks_daily_history(p_days integer default 30)
returns table (
  task_date date,
  total_count integer,
  done_count integer,
  skipped_count integer
)
language sql stable security definer set search_path = public as $$
  select l.task_date,
         count(*)::integer as total_count,
         count(*) filter (where l.status = 'done')::integer as done_count,
         count(*) filter (where l.status = 'skipped')::integer as skipped_count
    from public.daily_routine_logs l
   where l.user_id = auth.uid()
     and public.can_task_view(auth.uid())
     and l.task_date >= ((now() at time zone 'Asia/Aden')::date - greatest(coalesce(p_days, 30), 1))
   group by l.task_date
   order by l.task_date desc;
$$;

revoke all on function public.tasks_daily_history(integer) from public, anon;
grant execute on function public.tasks_daily_history(integer) to authenticated;

-- 3) Tab 2: Scheduled Tasks with Optional Reminder
create table if not exists public.scheduled_tasks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  title text not null,
  note text not null default '',
  priority text not null default 'normal' check (priority in ('normal','urgent')),
  due_at timestamptz not null,
  remind_enabled boolean not null default false,
  remind_at timestamptz,
  reminded_push_at timestamptz,
  status text not null default 'pending' check (status in ('pending','done')),
  snooze_count integer not null default 0,
  completed_at timestamptz,
  deleted_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_scheduled_tasks_user_status
  on public.scheduled_tasks (user_id, status, due_at) where deleted_at is null;

create index if not exists idx_scheduled_tasks_remind
  on public.scheduled_tasks (user_id, remind_at)
  where deleted_at is null and status = 'pending' and remind_enabled = true;

alter table public.scheduled_tasks enable row level security;

drop policy if exists sched_tasks_own on public.scheduled_tasks;
create policy sched_tasks_own on public.scheduled_tasks
  for all to authenticated
  using (user_id = auth.uid() and public.can_task_view(auth.uid()))
  with check (user_id = auth.uid() and public.can_task_view(auth.uid()));

create or replace function public.tasks_scheduled_save(
  p_id uuid default null,
  p_title text default '',
  p_note text default '',
  p_priority text default 'normal',
  p_due_at timestamptz default now(),
  p_remind_enabled boolean default false,
  p_remind_at timestamptz default null
)
returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  v_title text := trim(coalesce(p_title, ''));
  v_note text := trim(coalesce(p_note, ''));
  v_prio text := case when p_priority = 'urgent' then 'urgent' else 'normal' end;
  v_rem_en boolean := coalesce(p_remind_enabled, false);
  v_rem_at timestamptz := case when coalesce(p_remind_enabled, false) then coalesce(p_remind_at, p_due_at) else null end;
  v_id uuid := p_id;
begin
  if not public.can_task_view(v_uid) then raise exception 'not allowed'; end if;
  if v_title = '' then raise exception 'name required'; end if;

  if v_id is null then
    insert into public.scheduled_tasks (
      user_id, title, note, priority, due_at, remind_enabled, remind_at
    ) values (
      v_uid, v_title, v_note, v_prio, coalesce(p_due_at, now()), v_rem_en, v_rem_at
    )
    returning id into v_id;
  else
    update public.scheduled_tasks
       set title = v_title,
           note = v_note,
           priority = v_prio,
           due_at = coalesce(p_due_at, due_at),
           remind_enabled = v_rem_en,
           remind_at = v_rem_at,
           reminded_push_at = null,
           updated_at = now()
     where id = v_id and user_id = v_uid and deleted_at is null;
    if not found then raise exception 'report not found'; end if;
  end if;

  return v_id;
end $$;

revoke all on function public.tasks_scheduled_save(uuid, text, text, text, timestamptz, boolean, timestamptz) from public, anon;
grant execute on function public.tasks_scheduled_save(uuid, text, text, text, timestamptz, boolean, timestamptz) to authenticated;

create or replace function public.tasks_scheduled_set_status(
  p_id uuid,
  p_status text,
  p_note text default null
)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
begin
  if not public.can_task_view(v_uid) then raise exception 'not allowed'; end if;
  if p_status not in ('pending', 'done') then raise exception 'invalid status'; end if;
  update public.scheduled_tasks
     set status = p_status,
         note = coalesce(p_note, note),
         completed_at = case when p_status = 'done' then coalesce(completed_at, now()) else null end,
         updated_at = now()
   where id = p_id and user_id = v_uid and deleted_at is null;
  if not found then raise exception 'report not found'; end if;
end $$;

revoke all on function public.tasks_scheduled_set_status(uuid, text, text) from public, anon;
grant execute on function public.tasks_scheduled_set_status(uuid, text, text) to authenticated;

create or replace function public.tasks_scheduled_snooze(
  p_id uuid,
  p_new_due_at timestamptz,
  p_new_remind_at timestamptz default null,
  p_note text default null
)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
begin
  if not public.can_task_view(v_uid) then raise exception 'not allowed'; end if;
  update public.scheduled_tasks
     set due_at = p_new_due_at,
         remind_at = case when remind_enabled then coalesce(p_new_remind_at, p_new_due_at) else null end,
         reminded_push_at = null,
         snooze_count = snooze_count + 1,
         note = coalesce(p_note, note),
         status = 'pending',
         completed_at = null,
         updated_at = now()
   where id = p_id and user_id = v_uid and deleted_at is null;
  if not found then raise exception 'report not found'; end if;
end $$;

revoke all on function public.tasks_scheduled_snooze(uuid, timestamptz, timestamptz, text) from public, anon;
grant execute on function public.tasks_scheduled_snooze(uuid, timestamptz, timestamptz, text) to authenticated;

create or replace function public.tasks_scheduled_delete(p_id uuid)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.can_task_view(auth.uid()) then raise exception 'not allowed'; end if;
  update public.scheduled_tasks
     set deleted_at = now(), updated_at = now()
   where id = p_id and user_id = auth.uid() and deleted_at is null;
end $$;

revoke all on function public.tasks_scheduled_delete(uuid) from public, anon;
grant execute on function public.tasks_scheduled_delete(uuid) to authenticated;

-- 4) Tab 3: Manager / Deputy Directives to Users (General Side)
create table if not exists public.task_directives (
  id uuid primary key default gen_random_uuid(),
  created_by uuid not null references public.profiles(id) on delete cascade,
  title text not null,
  details text not null default '',
  priority text not null default 'normal' check (priority in ('normal','urgent')),
  due_at timestamptz,
  remind_enabled boolean not null default false,
  remind_at timestamptz,
  deleted_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.task_directive_assignees (
  id uuid primary key default gen_random_uuid(),
  directive_id uuid not null references public.task_directives(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'new' check (status in ('new','in_progress','done','not_done','closed')),
  seen_at timestamptz,
  responded_at timestamptz,
  closed_at timestamptz,
  report_note text not null default '',
  reminded_push_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (directive_id, user_id)
);

create table if not exists public.task_directive_replies (
  id uuid primary key default gen_random_uuid(),
  assignee_id uuid not null references public.task_directive_assignees(id) on delete cascade,
  directive_id uuid not null references public.task_directives(id) on delete cascade,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  body text not null,
  action_kind text not null default 'reply',
  created_at timestamptz not null default now()
);

create index if not exists idx_task_dir_assignees_user
  on public.task_directive_assignees (user_id, status);
create index if not exists idx_task_dir_assignees_dir
  on public.task_directive_assignees (directive_id);
create index if not exists idx_task_dir_replies_assignee
  on public.task_directive_replies (assignee_id, created_at);

alter table public.task_directives enable row level security;
alter table public.task_directive_assignees enable row level security;
alter table public.task_directive_replies enable row level security;

-- Helper avoids RLS recursion
create or replace function public.is_directive_participant(p_directive_id uuid, p_uid uuid default auth.uid())
returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.task_directives d
     where d.id = p_directive_id and d.created_by = p_uid and d.deleted_at is null
  ) or exists (
    select 1 from public.task_directive_assignees a
     join public.task_directives d on d.id = a.directive_id
     where a.directive_id = p_directive_id and a.user_id = p_uid and d.deleted_at is null
  );
$$;

drop policy if exists task_directives_read on public.task_directives;
create policy task_directives_read on public.task_directives
  for select to authenticated
  using (public.can_task_view(auth.uid()) and public.is_directive_participant(id, auth.uid()));

drop policy if exists task_dir_assignees_read on public.task_directive_assignees;
create policy task_dir_assignees_read on public.task_directive_assignees
  for select to authenticated
  using (
    public.can_task_view(auth.uid()) and (
      user_id = auth.uid() or
      exists (select 1 from public.task_directives d where d.id = directive_id and d.created_by = auth.uid())
    )
  );

drop policy if exists task_dir_replies_read on public.task_directive_replies;
create policy task_dir_replies_read on public.task_directive_replies
  for select to authenticated
  using (
    public.can_task_view(auth.uid()) and exists (
      select 1 from public.task_directive_assignees a
      join public.task_directives d on d.id = a.directive_id
      where a.id = assignee_id
        and (a.user_id = auth.uid() or d.created_by = auth.uid())
    )
  );

-- Safe push dispatch helper using push_config
create or replace function public._tasks_send_push(p_items jsonb)
returns void
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_url text;
  v_secret text;
  v_anon text;
begin
  if p_items is null or jsonb_array_length(p_items) = 0 then return; end if;
  select value into v_url from public.push_config where key in ('edge_url', 'url', 'send_push_url') limit 1;
  if coalesce(v_url, '') = '' then
    v_url := 'https://eoxucwoohwwkiqvtgqqq.supabase.co/functions/v1/send-push';
  end if;
  select value into v_secret from public.push_config where key = 'secret' limit 1;
  select value into v_anon from public.push_config where key = 'anon_key' limit 1;
  if coalesce(v_secret, '') = '' then return; end if;

  perform net.http_post(
    url := v_url,
    headers := jsonb_strip_nulls(jsonb_build_object(
      'Content-Type', 'application/json',
      'x-push-secret', v_secret,
      'Authorization', case when coalesce(v_anon, '') <> '' then 'Bearer ' || v_anon else null end
    )),
    body := jsonb_build_object('items', p_items)
  );
exception when others then
  null;
end $$;

create or replace function public.tasks_directive_create(
  p_title text,
  p_details text default '',
  p_priority text default 'normal',
  p_due_at timestamptz default null,
  p_remind_enabled boolean default false,
  p_remind_at timestamptz default null,
  p_user_ids uuid[] default '{}'
)
returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  v_title text := trim(coalesce(p_title, ''));
  v_details text := trim(coalesce(p_details, ''));
  v_prio text := case when p_priority = 'urgent' then 'urgent' else 'normal' end;
  v_rem_en boolean := coalesce(p_remind_enabled, false);
  v_rem_at timestamptz := case when coalesce(p_remind_enabled, false) then coalesce(p_remind_at, p_due_at, now()) else null end;
  v_dir_id uuid;
  v_who text;
  v_items jsonb := '[]'::jsonb;
  r record;
begin
  if not public.can_task_assign(v_uid) then raise exception 'not allowed'; end if;
  if v_title = '' then raise exception 'name required'; end if;
  if coalesce(array_length(p_user_ids, 1), 0) = 0 then raise exception 'user required'; end if;

  select full_name into v_who from public.profiles where id = v_uid;

  insert into public.task_directives (
    created_by, title, details, priority, due_at, remind_enabled, remind_at
  ) values (
    v_uid, v_title, v_details, v_prio, p_due_at, v_rem_en, v_rem_at
  )
  returning id into v_dir_id;

  insert into public.task_directive_assignees (directive_id, user_id)
  select distinct v_dir_id, u
    from unnest(p_user_ids) as u
   where u <> v_uid;

  for r in
    select id, user_id from public.task_directive_assignees where directive_id = v_dir_id
  loop
    v_items := v_items || jsonb_build_array(jsonb_build_object(
      'user_id', r.user_id,
      'code', 'task_directive_new',
      'tab', 'tasks',
      'request_id', r.id,
      'params', jsonb_build_object('who', coalesce(v_who, 'الإدارة'), 'title', v_title)
    ));
  end loop;

  perform public._tasks_send_push(v_items);
  return v_dir_id;
end $$;

revoke all on function public.tasks_directive_create(text, text, text, timestamptz, boolean, timestamptz, uuid[]) from public, anon;
grant execute on function public.tasks_directive_create(text, text, text, timestamptz, boolean, timestamptz, uuid[]) to authenticated;

create or replace function public.tasks_directive_mark_seen(p_assignee_id uuid)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.can_task_view(auth.uid()) then raise exception 'not allowed'; end if;
  update public.task_directive_assignees
     set seen_at = coalesce(seen_at, now()),
         updated_at = now()
   where id = p_assignee_id and user_id = auth.uid();
end $$;

revoke all on function public.tasks_directive_mark_seen(uuid) from public, anon;
grant execute on function public.tasks_directive_mark_seen(uuid) to authenticated;

create or replace function public.tasks_directive_respond(
  p_assignee_id uuid,
  p_status text,
  p_note text default ''
)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  v_note text := trim(coalesce(p_note, ''));
  v_rec record;
  v_who text;
  v_target uuid;
begin
  if not public.can_task_view(v_uid) then raise exception 'not allowed'; end if;
  if p_status not in ('in_progress', 'done', 'not_done', 'closed') then
    raise exception 'invalid status';
  end if;

  select a.*, d.created_by, d.title
    into v_rec
    from public.task_directive_assignees a
    join public.task_directives d on d.id = a.directive_id
   where a.id = p_assignee_id and d.deleted_at is null;

  if v_rec is null then raise exception 'report not found'; end if;

  if p_status = 'closed' then
    if v_rec.created_by <> v_uid then raise exception 'not allowed'; end if;
  else
    if v_rec.user_id <> v_uid and v_rec.created_by <> v_uid then raise exception 'not allowed'; end if;
  end if;

  if p_status = 'not_done' and v_note = '' then
    raise exception 'reason required';
  end if;

  update public.task_directive_assignees
     set status = p_status,
         seen_at = coalesce(seen_at, now()),
         responded_at = case when user_id = v_uid then now() else responded_at end,
         closed_at = case when p_status = 'closed' then now() else null end,
         report_note = case when v_note <> '' then v_note else report_note end,
         updated_at = now()
   where id = p_assignee_id;

  if v_note <> '' or p_status in ('done', 'not_done', 'closed', 'in_progress') then
    insert into public.task_directive_replies (assignee_id, directive_id, sender_id, body, action_kind)
    values (
      p_assignee_id,
      v_rec.directive_id,
      v_uid,
      case
        when v_note <> '' then v_note
        when p_status = 'done' then 'تم تنفيذ المهمة'
        when p_status = 'in_progress' then 'بدأ العمل على المهمة'
        when p_status = 'closed' then 'تم اعتماد الإغلاق'
        else 'تحديث الحالة'
      end,
      p_status
    );
  end if;

  select full_name into v_who from public.profiles where id = v_uid;
  v_target := case when v_uid = v_rec.created_by then v_rec.user_id else v_rec.created_by end;

  perform public._tasks_send_push(jsonb_build_array(jsonb_build_object(
    'user_id', v_target,
    'code', 'task_directive_status',
    'tab', 'tasks',
    'request_id', p_assignee_id,
    'params', jsonb_build_object(
      'who', coalesce(v_who, 'موظف'),
      'title', v_rec.title,
      'status', p_status,
      'note', v_note
    )
  )));
end $$;

revoke all on function public.tasks_directive_respond(uuid, text, text) from public, anon;
grant execute on function public.tasks_directive_respond(uuid, text, text) to authenticated;

create or replace function public.tasks_directive_reply(
  p_assignee_id uuid,
  p_body text
)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  v_body text := trim(coalesce(p_body, ''));
  v_rec record;
  v_who text;
  v_target uuid;
begin
  if not public.can_task_view(v_uid) then raise exception 'not allowed'; end if;
  if v_body = '' then raise exception 'note required'; end if;

  select a.*, d.created_by, d.title
    into v_rec
    from public.task_directive_assignees a
    join public.task_directives d on d.id = a.directive_id
   where a.id = p_assignee_id and d.deleted_at is null;

  if v_rec is null then raise exception 'report not found'; end if;
  if v_rec.user_id <> v_uid and v_rec.created_by <> v_uid then
    raise exception 'not allowed';
  end if;

  if v_uid = v_rec.user_id then
    update public.task_directive_assignees
       set seen_at = coalesce(seen_at, now()),
           updated_at = now()
     where id = p_assignee_id;
  end if;

  insert into public.task_directive_replies (assignee_id, directive_id, sender_id, body, action_kind)
  values (p_assignee_id, v_rec.directive_id, v_uid, v_body, 'reply');

  select full_name into v_who from public.profiles where id = v_uid;
  v_target := case when v_uid = v_rec.created_by then v_rec.user_id else v_rec.created_by end;

  perform public._tasks_send_push(jsonb_build_array(jsonb_build_object(
    'user_id', v_target,
    'code', 'task_directive_reply',
    'tab', 'tasks',
    'request_id', p_assignee_id,
    'params', jsonb_build_object(
      'who', coalesce(v_who, 'مستخدم'),
      'title', v_rec.title,
      'body', v_body
    )
  )));
end $$;

revoke all on function public.tasks_directive_reply(uuid, text) from public, anon;
grant execute on function public.tasks_directive_reply(uuid, text) to authenticated;

create or replace function public.tasks_directive_delete(p_directive_id uuid)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.can_task_assign(auth.uid()) then raise exception 'not allowed'; end if;
  update public.task_directives
     set deleted_at = now(), updated_at = now()
   where id = p_directive_id and created_by = auth.uid() and deleted_at is null;
  if not found then raise exception 'report not found'; end if;
end $$;

revoke all on function public.tasks_directive_delete(uuid) from public, anon;
grant execute on function public.tasks_directive_delete(uuid) to authenticated;

create or replace function public.tasks_directives_feed()
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  v_received jsonb;
  v_sent jsonb;
begin
  if not public.can_task_view(v_uid) then raise exception 'not allowed'; end if;

  select coalesce(jsonb_agg(row_to_json(q) order by q.created_at desc), '[]'::jsonb)
    into v_received
    from (
      select a.id as assignee_id,
             d.id as directive_id,
             d.title,
             d.details,
             d.priority,
             d.due_at,
             d.remind_enabled,
             d.remind_at,
             d.created_by,
             coalesce(cp.full_name, 'الإدارة') as sender_name,
             coalesce(cp.role, '') as sender_role,
             a.status,
             a.seen_at,
             a.responded_at,
             a.closed_at,
             a.report_note,
             d.created_at,
             (
               select coalesce(jsonb_agg(jsonb_build_object(
                 'id', r.id,
                 'sender_id', r.sender_id,
                 'sender_name', coalesce(sp.full_name, 'مستخدم'),
                 'body', r.body,
                 'action_kind', r.action_kind,
                 'created_at', r.created_at
               ) order by r.created_at asc), '[]'::jsonb)
                 from public.task_directive_replies r
                 left join public.profiles sp on sp.id = r.sender_id
                where r.assignee_id = a.id
             ) as replies
        from public.task_directive_assignees a
        join public.task_directives d on d.id = a.directive_id
        left join public.profiles cp on cp.id = d.created_by
       where a.user_id = v_uid
         and d.deleted_at is null
    ) q;

  if public.can_task_assign(v_uid) then
    select coalesce(jsonb_agg(row_to_json(s) order by s.created_at desc), '[]'::jsonb)
      into v_sent
      from (
        select d.id as directive_id,
               d.title,
               d.details,
               d.priority,
               d.due_at,
               d.remind_enabled,
               d.remind_at,
               d.created_at,
               (
                 select coalesce(jsonb_agg(jsonb_build_object(
                   'assignee_id', a.id,
                   'user_id', a.user_id,
                   'user_name', coalesce(up.full_name, 'موظف'),
                   'user_role', coalesce(up.role, ''),
                   'status', a.status,
                   'seen_at', a.seen_at,
                   'responded_at', a.responded_at,
                   'closed_at', a.closed_at,
                   'report_note', a.report_note,
                   'replies', (
                     select coalesce(jsonb_agg(jsonb_build_object(
                       'id', r.id,
                       'sender_id', r.sender_id,
                       'sender_name', coalesce(sp.full_name, 'مستخدم'),
                       'body', r.body,
                       'action_kind', r.action_kind,
                       'created_at', r.created_at
                     ) order by r.created_at asc), '[]'::jsonb)
                       from public.task_directive_replies r
                       left join public.profiles sp on sp.id = r.sender_id
                      where r.assignee_id = a.id
                   )
                 ) order by up.full_name asc), '[]'::jsonb)
                   from public.task_directive_assignees a
                   left join public.profiles up on up.id = a.user_id
                  where a.directive_id = d.id
               ) as assignees
          from public.task_directives d
         where d.created_by = v_uid
           and d.deleted_at is null
      ) s;
  else
    v_sent := '[]'::jsonb;
  end if;

  return jsonb_build_object('received', v_received, 'sent', v_sent);
end $$;

revoke all on function public.tasks_directives_feed() from public, anon;
grant execute on function public.tasks_directives_feed() to authenticated;

-- 5) Alert Summary RPC (counts ONLY tasks where reminder was enabled and is due now)
create or replace function public.tasks_alert_summary()
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  v_sched jsonb;
  v_dir_rem jsonb;
  v_unread_dir integer := 0;
  v_due_count integer := 0;
begin
  if not public.can_task_view(v_uid) then
    return jsonb_build_object('due_count', 0, 'unread_directives', 0, 'due_items', '[]'::jsonb);
  end if;

  select coalesce(jsonb_agg(row_to_json(q) order by q.remind_at asc), '[]'::jsonb)
    into v_sched
    from (
      select s.id,
             'scheduled'::text as kind,
             s.title,
             s.note,
             s.priority,
             s.due_at,
             s.remind_at
        from public.scheduled_tasks s
       where s.user_id = v_uid
         and s.deleted_at is null
         and s.status = 'pending'
         and s.remind_enabled = true
         and s.remind_at is not null
         and s.remind_at <= now()
    ) q;

  select coalesce(jsonb_agg(row_to_json(dq) order by dq.remind_at asc), '[]'::jsonb)
    into v_dir_rem
    from (
      select a.id,
             'directive'::text as kind,
             d.title,
             d.details as note,
             d.priority,
             d.due_at,
             d.remind_at
        from public.task_directive_assignees a
        join public.task_directives d on d.id = a.directive_id
       where a.user_id = v_uid
         and d.deleted_at is null
         and a.status in ('new', 'in_progress')
         and d.remind_enabled = true
         and d.remind_at is not null
         and d.remind_at <= now()
    ) dq;

  select count(*)::integer
    into v_unread_dir
    from public.task_directive_assignees a
    join public.task_directives d on d.id = a.directive_id
   where a.user_id = v_uid
     and d.deleted_at is null
     and a.status = 'new';

  v_due_count := jsonb_array_length(v_sched) + jsonb_array_length(v_dir_rem);

  return jsonb_build_object(
    'due_count', v_due_count,
    'unread_directives', v_unread_dir,
    'due_items', v_sched || v_dir_rem
  );
end $$;

revoke all on function public.tasks_alert_summary() from public, anon;
grant execute on function public.tasks_alert_summary() to authenticated;

-- 6) Background Scheduled Reminder Dispatcher (optional pg_cron job every 2 minutes)
create or replace function public.tasks_dispatch_due_reminders()
returns integer
language plpgsql security definer set search_path = public as $$
declare
  v_items jsonb := '[]'::jsonb;
  r record;
  v_cnt integer := 0;
begin
  for r in
    select id, user_id, title
      from public.scheduled_tasks
     where deleted_at is null
       and status = 'pending'
       and remind_enabled = true
       and remind_at is not null
       and remind_at <= now()
       and reminded_push_at is null
     limit 100
  loop
    v_items := v_items || jsonb_build_array(jsonb_build_object(
      'user_id', r.user_id,
      'code', 'task_reminder',
      'tab', 'tasks',
      'request_id', r.id,
      'params', jsonb_build_object('title', r.title)
    ));
    update public.scheduled_tasks set reminded_push_at = now() where id = r.id;
    v_cnt := v_cnt + 1;
  end loop;

  for r in
    select a.id, a.user_id, d.title
      from public.task_directive_assignees a
      join public.task_directives d on d.id = a.directive_id
     where d.deleted_at is null
       and a.status in ('new', 'in_progress')
       and d.remind_enabled = true
       and d.remind_at is not null
       and d.remind_at <= now()
       and a.reminded_push_at is null
     limit 100
  loop
    v_items := v_items || jsonb_build_array(jsonb_build_object(
      'user_id', r.user_id,
      'code', 'task_reminder',
      'tab', 'tasks',
      'request_id', r.id,
      'params', jsonb_build_object('title', r.title)
    ));
    update public.task_directive_assignees set reminded_push_at = now() where id = r.id;
    v_cnt := v_cnt + 1;
  end loop;

  if v_cnt > 0 then
    perform public._tasks_send_push(v_items);
  end if;
  return v_cnt;
end $$;

-- Register tables for Realtime updates safely
do $$
declare t text;
begin
  foreach t in array array['daily_routine_items', 'daily_routine_logs', 'scheduled_tasks', 'task_directives', 'task_directive_assignees', 'task_directive_replies'] loop
    begin
      execute format('alter publication supabase_realtime add table public.%I', t);
    exception when duplicate_object then
      null;
    end;
  end loop;
end $$;

-- Schedule pg_cron job if pg_cron extension is available
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    begin
      perform cron.unschedule('alzalab_task_reminders');
    exception when others then
      null;
    end;
    perform cron.schedule('alzalab_task_reminders', '*/2 * * * *', 'select public.tasks_dispatch_due_reminders();');
  end if;
exception when others then
  null;
end $$;

notify pgrst, 'reload schema';
