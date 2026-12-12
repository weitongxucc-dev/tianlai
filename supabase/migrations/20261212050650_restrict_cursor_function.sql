-- Only the INSERT/UPDATE trigger needs this function. Never expose it as RPC.
revoke execute on function public.assign_sync_operation_cursor() from public, anon, authenticated;
