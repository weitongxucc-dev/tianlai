-- TL-007 sync outbox schema.
-- Apply only after configuring Supabase Auth and replacing the local owner id.

create table if not exists public.sync_operations (
  operation_id text primary key,
  owner_id uuid not null references auth.users(id) on delete cascade,
  entity_type text not null,
  entity_id text not null,
  kind text not null,
  payload text not null default '',
  payload_sha256 text not null,
  base_revision integer,
  local_revision integer,
  status text not null check (status in ('pending', 'sending', 'succeeded', 'failed', 'conflict')),
  tombstone boolean not null default false,
  error text,
  attempt_count integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.sync_media_states (
  media_id text primary key,
  owner_id uuid not null references auth.users(id) on delete cascade,
  operation_id text not null unique references public.sync_operations(operation_id) on delete cascade,
  state text not null check (state in ('pending', 'uploading', 'ready', 'failed', 'deleted')),
  bytes bigint not null default 0,
  sha256 text,
  error text,
  updated_at timestamptz not null default now()
);

create table if not exists public.sync_conflicts (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  operation_id text not null,
  entity_type text not null,
  entity_id text not null,
  local_revision integer,
  remote_revision integer,
  local_payload_sha256 text not null,
  remote_payload_sha256 text not null,
  status text not null default 'open' check (status in ('open', 'resolved', 'dismissed')),
  created_at timestamptz not null default now()
);

alter table public.sync_operations enable row level security;
alter table public.sync_media_states enable row level security;
alter table public.sync_conflicts enable row level security;

create policy "sync operations owner access"
  on public.sync_operations for all to authenticated
  using ((select auth.uid()) = owner_id)
  with check ((select auth.uid()) = owner_id);

create policy "sync media owner access"
  on public.sync_media_states for all to authenticated
  using ((select auth.uid()) = owner_id)
  with check ((select auth.uid()) = owner_id);

create policy "sync conflicts owner access"
  on public.sync_conflicts for all to authenticated
  using ((select auth.uid()) = owner_id)
  with check ((select auth.uid()) = owner_id);

create index if not exists sync_operations_owner_status
  on public.sync_operations(owner_id, status, updated_at);
create index if not exists sync_conflicts_owner_status
  on public.sync_conflicts(owner_id, status, created_at);
