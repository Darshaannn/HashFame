-- 0023_agency_creator_relationships.sql
-- Agency-scoped creator representation with explicit creator consent.
-- Keyed by organization_id (not talent_manager_profiles.user_id) so representation
-- never transfers automatically if a talent manager changes organizations.

create table if not exists public.agency_creator_relationships (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  creator_id uuid not null references public.creator_profiles(user_id) on delete cascade,
  invited_by uuid not null references public.accounts(id) on delete cascade,
  status text not null default 'pending'
    check (status in ('pending', 'accepted', 'declined', 'revoked')),
  notes text check (notes is null or char_length(btrim(notes)) <= 500),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_agency_creator_org_status
  on public.agency_creator_relationships(organization_id, status);

create index if not exists idx_agency_creator_creator_status
  on public.agency_creator_relationships(creator_id, status);

-- Prevent duplicate pending or active accepted invitations for the same agency & creator.
create unique index if not exists uq_agency_creator_active_or_pending
  on public.agency_creator_relationships(organization_id, creator_id)
  where status in ('pending', 'accepted');

drop trigger if exists agency_creator_relationships_updated
  on public.agency_creator_relationships;
create trigger agency_creator_relationships_updated
  before update on public.agency_creator_relationships
  for each row execute function private.touch_updated_at();

alter table public.agency_creator_relationships enable row level security;

create policy agency_creator_read
  on public.agency_creator_relationships
  for select to authenticated
  using (
    (
      creator_id = (select auth.uid())
      or exists (
        select 1 from public.organization_memberships om
        where om.organization_id = agency_creator_relationships.organization_id
          and om.user_id = (select auth.uid())
          and om.membership_status = 'active'
      )
      or private.is_admin()
    )
    and private.is_active()
  );

create policy agency_creator_insert
  on public.agency_creator_relationships
  for insert to authenticated
  with check (
    status = 'pending'
    and invited_by = (select auth.uid())
    and exists (
      select 1 from public.organization_memberships om
      where om.organization_id = agency_creator_relationships.organization_id
        and om.user_id = (select auth.uid())
        and om.membership_status = 'active'
    )
    and private.is_active()
  );

create policy agency_creator_update
  on public.agency_creator_relationships
  for update to authenticated
  using (
    (
      creator_id = (select auth.uid())
      or exists (
        select 1 from public.organization_memberships om
        where om.organization_id = agency_creator_relationships.organization_id
          and om.user_id = (select auth.uid())
          and om.membership_status = 'active'
      )
      or private.is_admin()
    )
    and private.is_active()
  )
  with check (
    (
      creator_id = (select auth.uid())
      or exists (
        select 1 from public.organization_memberships om
        where om.organization_id = agency_creator_relationships.organization_id
          and om.user_id = (select auth.uid())
          and om.membership_status = 'active'
      )
      or private.is_admin()
    )
    and private.is_active()
  );

create policy agency_creator_delete
  on public.agency_creator_relationships
  for delete to authenticated
  using (
    (
      creator_id = (select auth.uid())
      or exists (
        select 1 from public.organization_memberships om
        where om.organization_id = agency_creator_relationships.organization_id
          and om.user_id = (select auth.uid())
          and om.membership_status = 'active'
      )
      or private.is_admin()
    )
    and private.is_active()
  );

grant select, insert, update, delete
  on public.agency_creator_relationships to authenticated;
