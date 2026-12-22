-- Migration 0029: Restore agency representation consent rules and history preservation
-- Ports the corrected agency_creator_update policy and DELETE privilege revocation
-- without modifying merged migration 0028.

drop policy if exists agency_creator_update on public.agency_creator_relationships;
create policy agency_creator_update
  on public.agency_creator_relationships
  for update to authenticated
  using (
    private.is_active()
    and (
      creator_id = (select auth.uid())
      or private.has_org_role(organization_id, array['owner', 'manager', 'editor'])
      or private.is_admin()
    )
  )
  with check (
    private.is_active()
    and (
      (
        creator_id = (select auth.uid())
        and status in ('accepted', 'declined', 'revoked')
      )
      or (
        private.has_org_role(organization_id, array['owner', 'manager', 'editor'])
        and status in ('cancelled', 'revoked')
      )
      or private.is_admin()
    )
  );

drop policy if exists agency_creator_delete on public.agency_creator_relationships;
revoke delete on public.agency_creator_relationships from authenticated;
