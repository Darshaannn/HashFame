-- Functional SQL tests for 0024_unified_discovery_pagination_and_rls.sql
-- Verifies private.is_eligible_creator and public.search_unified_creators exist.

begin;

do $$
begin
  if not exists (
    select 1
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'private' and p.proname = 'is_eligible_creator'
  ) then
    raise exception 'private.is_eligible_creator function missing';
  end if;

  if not exists (
    select 1
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'search_unified_creators'
  ) then
    raise exception 'public.search_unified_creators function missing';
  end if;
end $$;

rollback;
