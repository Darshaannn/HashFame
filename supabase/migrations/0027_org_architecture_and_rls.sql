-- 0027_org_architecture_and_rls.sql
-- Multi-role, multi-organisation architecture, team invitations, last-owner protection,
-- explicit creator delegation, and viewer write-protection.

-- 1. Permission helper treating legacy 'member' as 'viewer'
create or replace function private.has_org_role(p_org_id uuid, p_roles text[])
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.organization_memberships om
    where om.organization_id = p_org_id
      and om.user_id = (select auth.uid())
      and om.membership_status = 'active'
      and (
        om.membership_role::text = any(p_roles)
        or (om.membership_role::text = 'member' and 'viewer' = any(p_roles))
      )
  );
$$;

revoke all on function private.has_org_role(uuid, text[]) from public;
grant execute on function private.has_org_role(uuid, text[]) to authenticated;

-- 2. Last-owner protection trigger (concurrency-safe via row lock on organization)
create or replace function private.guard_last_org_owner()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_remaining_owners int;
begin
  if old.membership_role = 'owner' and old.membership_status = 'active' then
    if tg_op = 'DELETE'
       or new.membership_role <> 'owner'
       or new.membership_status <> 'active' then
      perform 1 from public.organizations where id = old.organization_id for update;
      select count(*) into v_remaining_owners
      from public.organization_memberships
      where organization_id = old.organization_id
        and user_id <> old.user_id
        and membership_role = 'owner'
        and membership_status = 'active';
      if v_remaining_owners = 0 then
        raise exception 'Cannot remove or demote the last active owner of an organization'
          using errcode = '23514';
      end if;
    end if;
  end if;
  return coalesce(new, old);
end;
$$;

drop trigger if exists trg_guard_last_org_owner on public.organization_memberships;
create trigger trg_guard_last_org_owner
  before update or delete on public.organization_memberships
  for each row execute function private.guard_last_org_owner();

-- 3. Organization invitations table
create table if not exists public.organization_invitations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  invited_email text not null check (char_length(btrim(invited_email)) between 3 and 254),
  role public.membership_role not null default 'viewer',
  invited_by uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'pending'
    check (status in ('pending', 'accepted', 'declined', 'cancelled', 'expired')),
  expires_at timestamptz not null default (now() + interval '7 days'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists uq_org_invitations_pending
  on public.organization_invitations(organization_id, lower(btrim(invited_email)))
  where status = 'pending';

create trigger org_invitations_updated
  before update on public.organization_invitations
  for each row execute function private.touch_updated_at();

alter table public.organization_invitations enable row level security;

create policy org_invitations_read
  on public.organization_invitations
  for select to authenticated
  using (
    private.is_active()
    and (
      private.has_org_role(organization_id, array['owner', 'manager'])
      or lower(btrim(invited_email)) = lower(btrim(coalesce(auth.jwt() ->> 'email', '')))
      or private.is_admin()
    )
  );

grant select on public.organization_invitations to authenticated;

-- 4. Explicit, revocable creator-specific delegation
create table if not exists public.creator_delegations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  creator_id uuid not null references public.creator_profiles(user_id) on delete cascade,
  delegate_user_id uuid not null references public.profiles(id) on delete cascade,
  granted_by uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'active' check (status in ('active', 'revoked')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists uq_creator_delegations_active
  on public.creator_delegations(organization_id, creator_id, delegate_user_id)
  where status = 'active';

create trigger creator_delegations_updated
  before update on public.creator_delegations
  for each row execute function private.touch_updated_at();

alter table public.creator_delegations enable row level security;

create policy creator_delegations_read
  on public.creator_delegations
  for select to authenticated
  using (
    private.is_active()
    and (
      creator_id = (select auth.uid())
      or delegate_user_id = (select auth.uid())
      or private.has_org_role(organization_id, array['owner', 'manager'])
      or private.is_admin()
    )
  );

create policy creator_delegations_write
  on public.creator_delegations
  for all to authenticated
  using (
    private.is_active()
    and (creator_id = (select auth.uid()) or private.has_org_role(organization_id, array['owner', 'manager']))
  )
  with check (
    private.is_active()
    and (creator_id = (select auth.uid()) or private.has_org_role(organization_id, array['owner', 'manager']))
  );

grant select, insert, update, delete on public.creator_delegations to authenticated;

-- 5. RPCs
create or replace function public.create_organization_with_owner(
  p_type public.organization_type,
  p_name text,
  p_website_domain text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_org_id uuid;
begin
  if v_uid is null or not private.is_active() then
    raise exception 'Active account required' using errcode = '42501';
  end if;

  insert into public.organizations (type, name, website_domain, created_by)
  values (p_type, btrim(p_name), nullif(btrim(p_website_domain), ''), v_uid)
  returning id into v_org_id;

  insert into public.organization_memberships (organization_id, user_id, membership_role, membership_status)
  values (v_org_id, v_uid, 'owner', 'active');

  return v_org_id;
end;
$$;

revoke all on function public.create_organization_with_owner(public.organization_type, text, text) from public, anon;
grant execute on function public.create_organization_with_owner(public.organization_type, text, text) to authenticated;

create or replace function public.add_professional_role(
  p_role public.professional_role,
  p_make_primary boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_role_id uuid;
begin
  if v_uid is null or not private.is_active() then
    raise exception 'Active account required' using errcode = '42501';
  end if;
  if p_role = 'admin' then
    raise exception 'Cannot self-assign admin role' using errcode = '42501';
  end if;

  if p_make_primary then
    update public.professional_roles
    set is_primary = false
    where user_id = v_uid and status = 'active' and is_primary = true;
  end if;

  insert into public.professional_roles (user_id, role_type, status, is_primary)
  values (v_uid, p_role, 'active', p_make_primary)
  on conflict (user_id, role_type) where status = 'active'
  do update set is_primary = case when p_make_primary then true else public.professional_roles.is_primary end
  returning id into v_role_id;

  return v_role_id;
end;
$$;

revoke all on function public.add_professional_role(public.professional_role, boolean) from public, anon;
grant execute on function public.add_professional_role(public.professional_role, boolean) to authenticated;

-- 6. Viewer write-protection on agency_creator_relationships
drop policy if exists agency_creator_insert on public.agency_creator_relationships;
create policy agency_creator_insert
  on public.agency_creator_relationships
  for insert to authenticated
  with check (
    status = 'pending'
    and invited_by = (select auth.uid())
    and private.has_org_role(organization_id, array['owner', 'manager', 'editor'])
    and private.is_active()
  );
