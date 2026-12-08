-- 0024_creator_discovery_permissions.sql
-- Fix creator discovery permissions for authenticated users:
-- 1. Explicitly revoke default privileges on creator_directory_commercial from anon/authenticated.
-- 2. Remove anonymous access from creator_directory and restrict authenticated reads to active accounts.
-- 3. Allow active authenticated users to read public.profiles rows of active creators
--    so registered creator discovery (profiles!inner) returns eligible creators without
--    exposing non-creator profiles or private contact details.

revoke all on public.creator_directory_commercial from anon, authenticated;

revoke all on public.creator_directory from anon;
drop policy if exists "creator_directory_read_anon" on public.creator_directory;
drop policy if exists "creator_directory_read_authenticated" on public.creator_directory;
create policy "creator_directory_read_authenticated"
  on public.creator_directory
  for select
  to authenticated
  using (private.is_active());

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
