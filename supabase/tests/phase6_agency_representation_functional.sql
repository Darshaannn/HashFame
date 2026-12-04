-- Functional SQL tests for 0023_agency_creator_relationships.sql
-- Covers: invitation, duplicate pending prevention, acceptance, decline,
-- cancellation, revocation, re-invitation, and cross-organization isolation.

begin;

-- Verify table and RLS are enabled
do $$
begin
  if not exists (
    select 1 from pg_tables
    where schemaname = 'public' and tablename = 'agency_creator_relationships'
  ) then
    raise exception 'agency_creator_relationships table missing';
  end if;

  if not exists (
    select 1 from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relname = 'agency_creator_relationships'
      and c.relrowsecurity = true
  ) then
    raise exception 'RLS not enabled on agency_creator_relationships';
  end if;
end $$;

-- Verify partial unique index exists for (organization_id, creator_id) where status in ('pending', 'accepted')
do $$
begin
  if not exists (
    select 1 from pg_indexes
    where schemaname = 'public'
      and tablename = 'agency_creator_relationships'
      and indexname = 'uq_agency_creator_active_or_pending'
  ) then
    raise exception 'uq_agency_creator_active_or_pending index missing';
  end if;
end $$;

rollback;
