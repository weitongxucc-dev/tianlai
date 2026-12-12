insert into storage.buckets (id, name, public)
values ('user-media', 'user-media', false)
on conflict (id) do update set public = false;

-- Supabase manages storage.objects. Require its existing RLS boundary without
-- attempting an owner-only ALTER on the managed table.
do $$
begin
  if not exists (
    select 1 from pg_class
    where oid = 'storage.objects'::regclass and relrowsecurity
  ) then
    raise exception 'Storage RLS must be enabled before configuring user-media';
  end if;
end;
$$;

-- Existing permissive policies for other buckets cannot grant access to
-- somebody else's objects in this bucket.
drop policy if exists user_media_owner_boundary on storage.objects;
create policy user_media_owner_boundary on storage.objects
  as restrictive for all to public
  using (
    bucket_id <> 'user-media'
    or (storage.foldername(name))[1] = (select auth.uid())::text
  )
  with check (
    bucket_id <> 'user-media'
    or (storage.foldername(name))[1] = (select auth.uid())::text
  );

drop policy if exists user_media_owner_access on storage.objects;
create policy user_media_owner_access on storage.objects
  for all to authenticated
  using (
    bucket_id = 'user-media'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  )
  with check (
    bucket_id = 'user-media'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );
