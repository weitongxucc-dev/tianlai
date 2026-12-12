-- Allocate cursors after obtaining the owner's transaction lock so a client
-- advancing its cursor cannot skip an earlier concurrent commit for that owner.
lock table public.sync_operations in access exclusive mode;
create sequence public.sync_operation_cursor_seq;
alter table public.sync_operations add column server_cursor bigint;
with ranked as (
  select operation_id, row_number() over (order by created_at, local_revision nulls last, operation_id) as n
  from public.sync_operations
)
update public.sync_operations op set server_cursor = ranked.n
from ranked where op.operation_id = ranked.operation_id;
select setval('public.sync_operation_cursor_seq', coalesce(max(server_cursor), 0) + 1, false) from public.sync_operations;
create function public.assign_sync_operation_cursor() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    perform pg_advisory_xact_lock(hashtextextended(new.owner_id::text, 0));
    new.server_cursor := nextval('public.sync_operation_cursor_seq');
  elsif (new.operation_id, new.owner_id, new.entity_type, new.entity_id, new.kind,
         new.payload, new.payload_sha256, new.local_revision, new.base_revision, new.tombstone)
        is distinct from (old.operation_id, old.owner_id, old.entity_type, old.entity_id, old.kind,
         old.payload, old.payload_sha256, old.local_revision, old.base_revision, old.tombstone) then
    raise exception 'Operation identity and content are immutable';
  else
    new.server_cursor := old.server_cursor;
  end if;
  return new;
end;
$$;
create trigger sync_operation_cursor before insert or update on public.sync_operations
for each row execute function public.assign_sync_operation_cursor();
alter table public.sync_operations alter column server_cursor set not null;
create unique index sync_operations_owner_cursor on public.sync_operations(owner_id, server_cursor);
