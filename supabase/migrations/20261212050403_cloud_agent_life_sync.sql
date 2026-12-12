-- The existing outbox is the commit-ordered log. Concurrent branches stay
-- in that log so devices can register conflicts without losing either edit.
do $$
declare
  table_name text;
begin
  foreach table_name in array array[
    'life_daily_metrics_cloud', 'life_diet_entries_cloud',
    'agent_threads_cloud', 'agent_messages_cloud', 'agent_memories_cloud',
    'agent_tasks_cloud', 'agent_schedules_cloud', 'agent_connectors_cloud'
  ] loop
    execute format('create table if not exists public.%I (
      id text not null,
      owner_id uuid not null references auth.users(id) on delete cascade,
      operation_id text not null unique,
      revision integer not null default 1 check (revision > 0),
      payload jsonb not null,
      deleted_at timestamptz,
      updated_at timestamptz not null default now(),
      primary key (owner_id, id)
    )', table_name);
    execute format('alter table public.%I enable row level security', table_name);
    execute format('drop policy if exists cloud_entity_owner on public.%I', table_name);
    execute format('create policy cloud_entity_owner on public.%I
      for select to authenticated using ((select auth.uid()) = owner_id)', table_name);
    execute format('revoke all on public.%I from public, anon, authenticated', table_name);
    execute format('grant select on public.%I to authenticated', table_name);
    execute format('create index if not exists %I on public.%I(owner_id, updated_at, id)',
      table_name || '_owner_cursor', table_name);
  end loop;
end;
$$;

create or replace function public.project_agent_life_sync_operation()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  table_name text;
  envelope jsonb;
  snapshot jsonb;
  parent_id text;
  change_time timestamptz;
begin
  table_name := case new.entity_type
    when 'life_metric' then 'life_daily_metrics_cloud'
    when 'life_diet' then 'life_diet_entries_cloud'
    when 'agent_thread' then 'agent_threads_cloud'
    when 'agent_message' then 'agent_messages_cloud'
    when 'agent_memory' then 'agent_memories_cloud'
    when 'agent_task' then 'agent_tasks_cloud'
    when 'agent_schedule' then 'agent_schedules_cloud'
    when 'agent_connector' then 'agent_connectors_cloud'
  end;
  if table_name is null then return new; end if;

  envelope := new.payload::jsonb;
  snapshot := envelope -> 'data';
  parent_id := envelope ->> 'parent_operation_id';
  if jsonb_typeof(snapshot) is distinct from 'object'
     or (envelope - 'data' - 'parent_operation_id') <> '{}'::jsonb
     or new.local_revision is distinct from (coalesce(new.base_revision, 0) + 1)
     or new.local_revision < 1
     or (new.base_revision is not null and new.base_revision < 1)
     or (parent_id is null) <> (new.base_revision is null)
     or (parent_id is not null and (jsonb_typeof(envelope -> 'parent_operation_id') <> 'string' or parent_id = ''))
     or (new.tombstone and (parent_id is null or snapshot <> '{}'::jsonb))
     or new.kind <> (case when new.tombstone then 'delete' else 'upsert' end) then
    raise exception 'Invalid cloud entity operation' using errcode = '23514';
  end if;

  -- Accept only scalar display/scope metadata. Reject extra fields even on
  -- direct PostgREST writes to the outbox.
  if new.entity_type = 'agent_connector' and exists (
    select 1 from jsonb_each(snapshot) as field(key, value)
    where field.key not in (
      'name', 'provider', 'account_label', 'scope', 'status', 'read_only',
      'last_access_at', 'last_sync_at', 'revoked_at'
    ) or jsonb_typeof(field.value) not in ('null', case field.key
      when 'read_only' then 'boolean' else 'string' end)
  ) then
    raise exception 'Invalid connector metadata' using errcode = '23514';
  end if;

  -- The existing cursor trigger has acquired the owner's transaction lock.
  -- A client can retry this operation after its parent has reached the log.
  if parent_id is not null and not exists (
    select 1 from public.sync_operations as parent
    where parent.operation_id = parent_id and parent.owner_id = new.owner_id
      and parent.entity_type = new.entity_type and parent.entity_id = new.entity_id
      and parent.local_revision = new.base_revision
      and parent.server_cursor < new.server_cursor
  ) then
    raise exception 'Cloud entity parent is missing' using errcode = '23514';
  end if;

  change_time := clock_timestamp();
  if parent_id is null then
    execute format('insert into public.%I
      (id, owner_id, operation_id, revision, payload, updated_at)
      values ($1, $2, $3, $4, $5, $6) on conflict (owner_id, id) do nothing', table_name)
      using new.entity_id, new.owner_id, new.operation_id, new.local_revision, snapshot, change_time;
  else
    execute format('update public.%I set operation_id = $3, revision = $4,
      payload = $5, updated_at = $6, deleted_at = case when $7 then $6 end
      where owner_id = $2 and id = $1 and operation_id = $8 and revision = $9', table_name)
      using new.entity_id, new.owner_id, new.operation_id, new.local_revision,
        snapshot, change_time, new.tombstone, parent_id, new.base_revision;
  end if;
  return new;
end;
$$;

revoke all on function public.project_agent_life_sync_operation() from public, anon, authenticated;
drop trigger if exists project_agent_life_sync on public.sync_operations;
create trigger project_agent_life_sync after insert on public.sync_operations
for each row execute function public.project_agent_life_sync_operation();
