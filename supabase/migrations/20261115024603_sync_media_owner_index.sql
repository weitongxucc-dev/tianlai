-- TL-007 performance follow-up.
-- The owner predicate is used by every RLS policy on this table.
create index if not exists sync_media_states_owner
  on public.sync_media_states(owner_id);
