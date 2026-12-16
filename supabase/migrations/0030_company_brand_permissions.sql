-- 0030_company_brand_permissions.sql
-- Restrict company brand mutations to active owners/managers; deletion to owners/admin.
-- Prevent organisation_id reassignment. Preserve legitimate reads and admin rights.

-- 1. Replace the permissive write policy with granular policies
drop policy if exists company_brands_write on public.company_brands;
drop policy if exists company_brands_delete on public.company_brands;

-- 2. Insert: only active owners/managers (or admin)
create policy company_brands_insert
  on public.company_brands
  for insert to authenticated
  with check (
    private.is_active()
    and (
      private.has_org_role(organization_id, array['owner', 'manager'])
      or private.is_admin()
    )
  );

-- 3. Update: only active owners/managers (or admin); organisation_id immutable
create policy company_brands_update
  on public.company_brands
  for update to authenticated
  using (
    private.is_active()
    and (
      private.has_org_role(organization_id, array['owner', 'manager'])
      or private.is_admin()
    )
  )
  with check (
    private.is_active()
    and (
      private.has_org_role(organization_id, array['owner', 'manager'])
      or private.is_admin()
    )
    and organization_id = old.organization_id
  );

-- 4. Delete: only active owners (or admin)
create policy company_brands_delete
  on public.company_brands
  for delete to authenticated
  using (
    private.is_active()
    and (
      private.has_org_role(organization_id, array['owner'])
      or private.is_admin()
    )
  );