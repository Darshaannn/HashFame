-- 0024_creator_discovery_permissions.sql
-- Fix creator discovery permissions for authenticated users:
-- 1. Grant SELECT on public.creator_directory to authenticated (RLS already enabled in 0015).
-- 2. Allow active authenticated users to read public.profiles rows of active creators
--    so registered creator discovery (profiles!inner) returns eligible creators without
--    exposing non-creator profiles or private contact details.

grant select on public.creator_directory to authenticated;

drop policy if exists profiles_creator_discovery_read on public.profiles;
create policy profiles_creator_discovery_read
  on public.profiles
  for select
  to authenticated
  using (
    private.is_active()
    and account_state = 'active'
    and exists (
      select 1
      from public.creator_profiles cp
      where cp.user_id = profiles.id
    )
  );
