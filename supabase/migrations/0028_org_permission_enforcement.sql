-- 0028_org_permission_enforcement.sql
-- Checkpoint D: Organisation-wide permission enforcement across organizations,
-- organization_memberships, campaigns, and agency_creator_relationships.
-- Viewers and legacy 'member' roles are read-only for organisation writes.

-- 1. Organizations: only active owners/managers (or admin) can update
drop policy if exists organizations_update on public.organizations;
create policy organizations_update
  on public.organizations
  for update to authenticated
  using (
    private.is_active()
    and (private.has_org_role(id, array['owner', 'manager']) or private.is_admin())
  )
  with check (
    private.is_active()
    and (private.has_org_role(id, array['owner', 'manager']) or private.is_admin())
  );

-- 2. Organization memberships: direct table writes restricted to admin (users must use RPCs)
drop policy if exists memberships_insert on public.organization_memberships;
drop policy if exists memberships_update on public.organization_memberships;
drop policy if exists memberships_delete on public.organization_memberships;

create policy memberships_admin_write
  on public.organization_memberships
  for all to authenticated
  using (private.is_admin() and private.is_active())
  with check (private.is_admin() and private.is_active());

-- 3. Campaigns: only owner, manager, or editor (or admin) can write
drop policy if exists campaigns_insert on public.campaigns;
create policy campaigns_insert
  on public.campaigns
  for insert to authenticated
  with check (
    private.is_active()
    and (private.has_org_role(organization_id, array['owner', 'manager', 'editor']) or private.is_admin())
  );

drop policy if exists campaigns_update on public.campaigns;
create policy campaigns_update
  on public.campaigns
  for update to authenticated
  using (
    private.is_active()
    and (private.has_org_role(organization_id, array['owner', 'manager', 'editor']) or private.is_admin())
  )
  with check (
    private.is_active()
    and (private.has_org_role(organization_id, array['owner', 'manager', 'editor']) or private.is_admin())
  );

drop policy if exists campaigns_delete on public.campaigns;
create policy campaigns_delete
  on public.campaigns
  for delete to authenticated
  using (
    private.is_active()
    and (private.has_org_role(organization_id, array['owner', 'manager', 'editor']) or private.is_admin())
  );

-- 4. Agency creator relationships: preserve creator consent, require owner/manager/editor for org writes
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
      creator_id = (select auth.uid())
      or (
        private.has_org_role(organization_id, array['owner', 'manager', 'editor'])
        and status <> 'accepted'
      )
      or private.is_admin()
    )
  );

drop policy if exists agency_creator_delete on public.agency_creator_relationships;
create policy agency_creator_delete
  on public.agency_creator_relationships
  for delete to authenticated
  using (
    private.is_active()
    and (
      creator_id = (select auth.uid())
      or private.has_org_role(organization_id, array['owner', 'manager', 'editor'])
      or private.is_admin()
    )
  );
