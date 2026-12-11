-- 0027_org_architecture_and_rls.sql
-- Multi-role, multi-organisation architecture, idempotent org creation,
-- complete team invitation lifecycle, member role management, ownership transfer,
-- last-owner protection, and explicit creator delegation.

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

-- 3. Idempotency key on organizations for retry-safe workspace creation
alter table public.organizations
  add column if not exists idempotency_key text;

create unique index if not exists uq_organizations_idempotency
  on public.organizations(created_by, idempotency_key)
  where idempotency_key is not null;

-- 4. Organization invitations table (RPC-managed)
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

-- 5. Explicit, revocable creator-specific delegation
create table if not exists public.creator_delegations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid references public.organizations(id) on delete cascade,
  creator_id uuid not null references public.creator_profiles(user_id) on delete cascade,
  delegate_user_id uuid not null references public.profiles(id) on delete cascade,
  granted_by uuid not null references public.profiles(id) on delete cascade,
  scopes text[] not null default array['campaigns', 'outreach']::text[],
  expires_at timestamptz,
  status text not null default 'active' check (status in ('active', 'revoked')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists uq_creator_delegations_active
  on public.creator_delegations(coalesce(organization_id, '00000000-0000-0000-0000-000000000000'::uuid), creator_id, delegate_user_id)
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
      or (organization_id is not null and private.has_org_role(organization_id, array['owner', 'manager']))
      or private.is_admin()
    )
  );

grant select on public.creator_delegations to authenticated;

-- 6. Multi-role RPCs (concurrency-safe via row lock on profiles)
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

  perform 1 from public.profiles where id = v_uid for update;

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

  if p_make_primary then
    update public.profiles
    set primary_role_label = p_role
    where id = v_uid;
  end if;

  return v_role_id;
end;
$$;

revoke all on function public.add_professional_role(public.professional_role, boolean) from public, anon;
grant execute on function public.add_professional_role(public.professional_role, boolean) to authenticated;

create or replace function public.switch_primary_professional_role(
  p_role public.professional_role
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null or not private.is_active() then
    raise exception 'Active account required' using errcode = '42501';
  end if;
  if p_role = 'admin' then
    raise exception 'Cannot switch to admin role' using errcode = '42501';
  end if;

  perform 1 from public.profiles where id = v_uid for update;

  if not exists (
    select 1 from public.professional_roles
    where user_id = v_uid and role_type = p_role and status = 'active'
  ) then
    raise exception 'Role is not active for this account' using errcode = '42501';
  end if;

  update public.professional_roles
  set is_primary = (role_type = p_role)
  where user_id = v_uid and status = 'active';

  update public.profiles
  set primary_role_label = p_role
  where id = v_uid;
end;
$$;

revoke all on function public.switch_primary_professional_role(public.professional_role) from public, anon;
grant execute on function public.switch_primary_professional_role(public.professional_role) to authenticated;

-- 7. Concurrency-safe, idempotent organization creation with conflict detection
create or replace function public.create_organization_with_owner(
  p_type public.organization_type,
  p_name text,
  p_website_domain text default null,
  p_idempotency_key text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_org public.organizations%rowtype;
  v_key text := nullif(btrim(coalesce(p_idempotency_key, '')), '');
  v_name text := btrim(p_name);
  v_domain text := nullif(btrim(p_website_domain), '');
begin
  if v_uid is null or not private.is_active() then
    raise exception 'Active account required' using errcode = '42501';
  end if;

  insert into public.organizations (type, name, website_domain, created_by, idempotency_key)
  values (p_type, v_name, v_domain, v_uid, v_key)
  on conflict (created_by, idempotency_key) where idempotency_key is not null
  do nothing
  returning * into v_org;

  if v_org.id is not null then
    insert into public.organization_memberships (organization_id, user_id, membership_role, membership_status)
    values (v_org.id, v_uid, 'owner', 'active');
    return v_org.id;
  end if;

  select * into v_org
  from public.organizations
  where created_by = v_uid and idempotency_key = v_key;

  if v_org.type <> p_type
     or v_org.name <> v_name
     or coalesce(v_org.website_domain, '') <> coalesce(v_domain, '') then
    raise exception 'Idempotency key reused with conflicting payload' using errcode = '23505';
  end if;

  return v_org.id;
end;
$$;

revoke all on function public.create_organization_with_owner(public.organization_type, text, text, text) from public, anon;
grant execute on function public.create_organization_with_owner(public.organization_type, text, text, text) to authenticated;

-- 8. Complete team invitation & membership RPCs
create or replace function public.invite_organization_member(
  p_organization_id uuid,
  p_email text,
  p_role public.membership_role default 'viewer',
  p_expires_in_hours int default 168
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_inv_id uuid;
  v_email text := lower(btrim(p_email));
begin
  if v_uid is null or not private.is_active() then
    raise exception 'Active account required' using errcode = '42501';
  end if;
  if not private.has_org_role(p_organization_id, array['owner', 'manager']) then
    raise exception 'Insufficient organization permissions' using errcode = '42501';
  end if;
  if p_role in ('owner', 'manager') and not private.has_org_role(p_organization_id, array['owner']) then
    raise exception 'Only an owner can invite an owner or manager' using errcode = '42501';
  end if;
  if exists (
    select 1
    from public.organization_memberships om
    join auth.users u on u.id = om.user_id
    where om.organization_id = p_organization_id
      and om.membership_status = 'active'
      and lower(btrim(u.email)) = v_email
  ) then
    raise exception 'User is already an active member of this organization' using errcode = '23505';
  end if;

  -- Automatically expire stale pending invitations before issuing a replacement
  update public.organization_invitations
  set status = 'expired'
  where organization_id = p_organization_id
    and lower(btrim(invited_email)) = v_email
    and status = 'pending'
    and expires_at <= now();

  insert into public.organization_invitations (organization_id, invited_email, role, invited_by, expires_at)
  values (
    p_organization_id,
    v_email,
    p_role,
    v_uid,
    now() + make_interval(hours => greatest(coalesce(p_expires_in_hours, 168), 1))
  )
  returning id into v_inv_id;

  return v_inv_id;
end;
$$;

revoke all on function public.invite_organization_member(uuid, text, public.membership_role, int) from public, anon;
grant execute on function public.invite_organization_member(uuid, text, public.membership_role, int) to authenticated;

create or replace function public.respond_to_organization_invitation(
  p_invitation_id uuid,
  p_accept boolean
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_email text;
  v_inv public.organization_invitations%rowtype;
begin
  if v_uid is null or not private.is_active() then
    raise exception 'Active account required' using errcode = '42501';
  end if;

  select lower(btrim(u.email)) into v_email
  from auth.users u
  where u.id = v_uid
    and u.email_confirmed_at is not null;

  if v_email is null then
    raise exception 'Confirmed email required to respond to invitation' using errcode = '42501';
  end if;

  select * into v_inv
  from public.organization_invitations
  where id = p_invitation_id
  for update;

  if not found or v_inv.status <> 'pending' then
    raise exception 'Invitation is no longer pending' using errcode = '42501';
  end if;
  if lower(btrim(v_inv.invited_email)) <> v_email then
    raise exception 'Invitation recipient mismatch' using errcode = '42501';
  end if;
  if v_inv.expires_at <= now() then
    update public.organization_invitations set status = 'expired' where id = p_invitation_id;
    return 'expired';
  end if;

  update public.organization_invitations
  set status = case when p_accept then 'accepted' else 'declined' end
  where id = p_invitation_id;

  if p_accept then
    -- Revalidate inviter authority at acceptance time
    if not exists (
      select 1
      from public.profiles p
      join public.organization_memberships om
        on om.user_id = p.id and om.organization_id = v_inv.organization_id
      where p.id = v_inv.invited_by
        and p.account_state = 'active'
        and om.membership_status = 'active'
        and (
          om.membership_role = 'owner'
          or (om.membership_role = 'manager' and v_inv.role not in ('owner', 'manager'))
        )
    ) then
      raise exception 'Inviter no longer has authority for this invitation' using errcode = '42501';
    end if;

    insert into public.organization_memberships (organization_id, user_id, membership_role, membership_status)
    values (v_inv.organization_id, v_uid, v_inv.role, 'active')
    on conflict (organization_id, user_id)
    do update set membership_role = excluded.membership_role, membership_status = 'active'
    where public.organization_memberships.membership_status <> 'active';
    return 'accepted';
  end if;

  return 'declined';
end;
$$;

revoke all on function public.respond_to_organization_invitation(uuid, boolean) from public, anon;
grant execute on function public.respond_to_organization_invitation(uuid, boolean) to authenticated;

create or replace function public.cancel_organization_invitation(p_invitation_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_inv public.organization_invitations%rowtype;
begin
  if v_uid is null or not private.is_active() then
    raise exception 'Active account required' using errcode = '42501';
  end if;

  select * into v_inv
  from public.organization_invitations
  where id = p_invitation_id
  for update;

  if not found or v_inv.status <> 'pending' then
    raise exception 'Invitation is not pending' using errcode = '42501';
  end if;
  if not private.has_org_role(v_inv.organization_id, array['owner', 'manager']) then
    raise exception 'Insufficient organization permissions' using errcode = '42501';
  end if;
  if v_inv.role in ('owner', 'manager')
     and not private.has_org_role(v_inv.organization_id, array['owner']) then
    raise exception 'Only an owner can cancel an owner or manager invitation' using errcode = '42501';
  end if;

  update public.organization_invitations
  set status = 'cancelled'
  where id = p_invitation_id;
end;
$$;

revoke all on function public.cancel_organization_invitation(uuid) from public, anon;
grant execute on function public.cancel_organization_invitation(uuid) to authenticated;

create or replace function public.update_organization_member_role(
  p_organization_id uuid,
  p_user_id uuid,
  p_new_role public.membership_role
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_target public.organization_memberships%rowtype;
begin
  if v_uid is null or not private.is_active() then
    raise exception 'Active account required' using errcode = '42501';
  end if;
  if not private.has_org_role(p_organization_id, array['owner', 'manager']) then
    raise exception 'Insufficient organization permissions' using errcode = '42501';
  end if;
  if p_user_id = v_uid and not private.has_org_role(p_organization_id, array['owner']) then
    raise exception 'Cannot change your own role' using errcode = '42501';
  end if;

  select * into v_target
  from public.organization_memberships
  where organization_id = p_organization_id and user_id = p_user_id and membership_status = 'active'
  for update;

  if not found then
    raise exception 'Active member not found' using errcode = '23514';
  end if;

  if not private.has_org_role(p_organization_id, array['owner']) then
    if v_target.membership_role in ('owner', 'manager') or p_new_role in ('owner', 'manager') then
      raise exception 'Only an owner can manage owner or manager roles' using errcode = '42501';
    end if;
  end if;

  update public.organization_memberships
  set membership_role = p_new_role
  where organization_id = p_organization_id and user_id = p_user_id;
end;
$$;

revoke all on function public.update_organization_member_role(uuid, uuid, public.membership_role) from public, anon;
grant execute on function public.update_organization_member_role(uuid, uuid, public.membership_role) to authenticated;

create or replace function public.remove_organization_member(
  p_organization_id uuid,
  p_user_id uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_target public.organization_memberships%rowtype;
begin
  if v_uid is null or not private.is_active() then
    raise exception 'Active account required' using errcode = '42501';
  end if;

  select * into v_target
  from public.organization_memberships
  where organization_id = p_organization_id and user_id = p_user_id and membership_status = 'active'
  for update;

  if not found then
    raise exception 'Active member not found' using errcode = '23514';
  end if;

  if p_user_id <> v_uid then
    if not private.has_org_role(p_organization_id, array['owner', 'manager']) then
      raise exception 'Insufficient organization permissions' using errcode = '42501';
    end if;
    if v_target.membership_role in ('owner', 'manager')
       and not private.has_org_role(p_organization_id, array['owner']) then
      raise exception 'Only an owner can remove an owner or manager' using errcode = '42501';
    end if;
  end if;

  delete from public.organization_memberships
  where organization_id = p_organization_id and user_id = p_user_id;
end;
$$;

revoke all on function public.remove_organization_member(uuid, uuid) from public, anon;
grant execute on function public.remove_organization_member(uuid, uuid) to authenticated;

create or replace function public.transfer_organization_ownership(
  p_organization_id uuid,
  p_new_owner_id uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null or not private.is_active() then
    raise exception 'Active account required' using errcode = '42501';
  end if;
  perform 1 from public.organizations where id = p_organization_id for update;
  if not private.has_org_role(p_organization_id, array['owner']) then
    raise exception 'Only an owner can transfer ownership' using errcode = '42501';
  end if;
  if not exists (
    select 1
    from public.organization_memberships om
    join public.profiles p on p.id = om.user_id
    where om.organization_id = p_organization_id
      and om.user_id = p_new_owner_id
      and om.membership_status = 'active'
      and p.account_state = 'active'
  ) then
    raise exception 'Target user must be an active member with an active account' using errcode = '23514';
  end if;

  update public.organization_memberships
  set membership_role = 'owner'
  where organization_id = p_organization_id and user_id = p_new_owner_id;

  update public.organization_memberships
  set membership_role = 'manager'
  where organization_id = p_organization_id and user_id = v_uid and p_new_owner_id <> v_uid;
end;
$$;

revoke all on function public.transfer_organization_ownership(uuid, uuid) from public, anon;
grant execute on function public.transfer_organization_ownership(uuid, uuid) to authenticated;

-- 9. Creator delegation RPCs
create or replace function public.grant_creator_delegation(
  p_delegate_user_id uuid,
  p_organization_id uuid default null,
  p_scopes text[] default array['campaigns', 'outreach']::text[],
  p_expires_at timestamptz default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_del_id uuid;
begin
  if v_uid is null or not private.is_active() then
    raise exception 'Active account required' using errcode = '42501';
  end if;
  insert into public.creator_delegations (organization_id, creator_id, delegate_user_id, granted_by, scopes, expires_at)
  values (p_organization_id, v_uid, p_delegate_user_id, v_uid, p_scopes, p_expires_at)
  returning id into v_del_id;
  return v_del_id;
end;
$$;

revoke all on function public.grant_creator_delegation(uuid, uuid, text[], timestamptz) from public, anon;
grant execute on function public.grant_creator_delegation(uuid, uuid, text[], timestamptz) to authenticated;

create or replace function public.revoke_creator_delegation(p_delegation_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null or not private.is_active() then
    raise exception 'Active account required' using errcode = '42501';
  end if;
  update public.creator_delegations
  set status = 'revoked'
  where id = p_delegation_id
    and status = 'active'
    and (
      creator_id = v_uid
      or (organization_id is not null and private.has_org_role(organization_id, array['owner', 'manager']))
    );
end;
$$;

revoke all on function public.revoke_creator_delegation(uuid) from public, anon;
grant execute on function public.revoke_creator_delegation(uuid) to authenticated;

-- 10. Viewer write-protection on agency_creator_relationships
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
