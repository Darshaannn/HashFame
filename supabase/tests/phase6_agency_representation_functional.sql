-- Functional SQL tests for 0023_agency_creator_relationships.sql
-- Covers: structural checks, invitation, duplicate pending/accepted prevention,
-- creator consent enforcement, acceptance, decline, cancellation, revocation,
-- re-invitation, and organization-specific isolation.

begin;

-- 1. Structural checks: table, RLS, and partial unique index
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

  if not exists (
    select 1 from pg_indexes
    where schemaname = 'public'
      and tablename = 'agency_creator_relationships'
      and indexname = 'uq_agency_creator_active_or_pending'
  ) then
    raise exception 'uq_agency_creator_active_or_pending index missing';
  end if;
end $$;

-- 2. Functional & RLS tests
do $$
declare
  v_creator_id uuid := gen_random_uuid();
  v_agency_a_user uuid := gen_random_uuid();
  v_agency_b_user uuid := gen_random_uuid();
  v_agency_viewer uuid := gen_random_uuid();
  v_agency_legacy uuid := gen_random_uuid();
  v_org_a_id uuid := gen_random_uuid();
  v_org_b_id uuid := gen_random_uuid();
  v_rel_a_id uuid;
  v_rel_b_id uuid;
  v_count int;
  v_rows int;
  v_status text;
begin
  -- Seed auth.users (0003 trigger auto-creates public.profiles)
  insert into auth.users (id, email)
  values
    (v_creator_id, 'creator_0023_test@example.invalid'),
    (v_agency_a_user, 'agency_a_0023_test@example.invalid'),
    (v_agency_b_user, 'agency_b_0023_test@example.invalid'),
    (v_agency_viewer, 'agency_viewer_0023_test@example.invalid'),
    (v_agency_legacy, 'agency_legacy_0023_test@example.invalid');

  update public.profiles
  set display_name = 'Test Creator 0023', account_state = 'active'
  where id = v_creator_id;

  update public.profiles
  set display_name = 'Agency A Member', account_state = 'active'
  where id = v_agency_a_user;

  update public.profiles
  set display_name = 'Agency B Member', account_state = 'active'
  where id = v_agency_b_user;

  update public.profiles
  set display_name = 'Agency Viewer', account_state = 'active'
  where id = v_agency_viewer;

  update public.profiles
  set display_name = 'Agency Legacy Member', account_state = 'active'
  where id = v_agency_legacy;

  insert into public.creator_profiles (user_id, professional_name)
  values (v_creator_id, 'Test Creator 0023');

  insert into public.organizations (id, name, type, created_by)
  values
    (v_org_a_id, 'Agency Alpha', 'agency', v_agency_a_user),
    (v_org_b_id, 'Agency Beta', 'agency', v_agency_b_user);

  insert into public.organization_memberships (organization_id, user_id, membership_role, membership_status)
  values
    (v_org_a_id, v_agency_a_user, 'owner', 'active'),
    (v_org_b_id, v_agency_b_user, 'owner', 'active'),
    (v_org_a_id, v_agency_viewer, 'viewer', 'active'),
    (v_org_a_id, v_agency_legacy, 'member', 'active');

  -- Switch to authenticated role as Agency A member
  execute 'set local role authenticated';
  perform set_config('request.jwt.claims', json_build_object('sub', v_agency_a_user::text, 'role', 'authenticated')::text, true);

  -- A) Invitation by Agency A succeeds
  insert into public.agency_creator_relationships (organization_id, creator_id, invited_by, notes)
  values (v_org_a_id, v_creator_id, v_agency_a_user, 'Initial invite')
  returning id into v_rel_a_id;

  -- B) Duplicate pending invitation for same org+creator is blocked
  begin
    insert into public.agency_creator_relationships (organization_id, creator_id, invited_by)
    values (v_org_a_id, v_creator_id, v_agency_a_user);
    raise exception 'Expected unique_violation for duplicate pending invitation';
  exception when unique_violation then
    null;
  end;

  -- C) Agency A cannot accept or decline on creator's behalf (consent preserved)
  begin
    update public.agency_creator_relationships
    set status = 'accepted'
    where id = v_rel_a_id;
    raise exception 'Expected RLS check_violation when agency attempts to accept';
  exception when insufficient_privilege then
    null;
  end;

  begin
    update public.agency_creator_relationships
    set status = 'declined'
    where id = v_rel_a_id;
    raise exception 'Expected RLS check_violation when agency attempts to decline';
  exception when insufficient_privilege then
    null;
  end;

  select status into v_status from public.agency_creator_relationships where id = v_rel_a_id;
  if v_status <> 'pending' then
    raise exception 'Expected pending status after denied agency consent transitions, got %', v_status;
  end if;

  -- Creator cannot cancel a pending invitation for the agency
  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_id::text, 'role', 'authenticated')::text, true);
  begin
    update public.agency_creator_relationships
    set status = 'cancelled'
    where id = v_rel_a_id;
    raise exception 'Expected RLS check_violation when creator attempts to cancel';
  exception when insufficient_privilege then
    null;
  end;

  select status into v_status from public.agency_creator_relationships where id = v_rel_a_id;
  if v_status <> 'pending' then
    raise exception 'Expected pending status after denied creator cancellation, got %', v_status;
  end if;

  -- D) Creator accepts Agency A's invitation
  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_id::text, 'role', 'authenticated')::text, true);
  update public.agency_creator_relationships
  set status = 'accepted'
  where id = v_rel_a_id;
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then
    raise exception 'Expected 1 row updated on accept, got %', v_rows;
  end if;

  select status into v_status from public.agency_creator_relationships where id = v_rel_a_id;
  if v_status <> 'accepted' then
    raise exception 'Expected accepted status, got %', v_status;
  end if;

  -- E) Duplicate invitation while accepted is blocked for Agency A
  perform set_config('request.jwt.claims', json_build_object('sub', v_agency_a_user::text, 'role', 'authenticated')::text, true);
  begin
    insert into public.agency_creator_relationships (organization_id, creator_id, invited_by)
    values (v_org_a_id, v_creator_id, v_agency_a_user);
    raise exception 'Expected unique_violation for duplicate accepted invitation';
  exception when unique_violation then
    null;
  end;

  -- F) Organization-specific isolation: Agency B cannot see Agency A's relationship,
  --    and Agency B can independently invite the same creator
  perform set_config('request.jwt.claims', json_build_object('sub', v_agency_b_user::text, 'role', 'authenticated')::text, true);
  select count(*) into v_count from public.agency_creator_relationships where id = v_rel_a_id;
  if v_count <> 0 then
    raise exception 'Agency B should not see Agency A relationship';
  end if;

  insert into public.agency_creator_relationships (organization_id, creator_id, invited_by)
  values (v_org_b_id, v_creator_id, v_agency_b_user)
  returning id into v_rel_b_id;

  -- G) Creator declines Agency B's invitation
  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_id::text, 'role', 'authenticated')::text, true);
  update public.agency_creator_relationships
  set status = 'declined'
  where id = v_rel_b_id;
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then
    raise exception 'Expected 1 row updated on decline, got %', v_rows;
  end if;
  select status into v_status from public.agency_creator_relationships where id = v_rel_b_id;
  if v_status <> 'declined' then
    raise exception 'Expected declined status, got %', v_status;
  end if;

  -- H) Re-invitation after decline succeeds, and Agency B cancels (status = 'cancelled') preserving history
  perform set_config('request.jwt.claims', json_build_object('sub', v_agency_b_user::text, 'role', 'authenticated')::text, true);
  insert into public.agency_creator_relationships (organization_id, creator_id, invited_by)
  values (v_org_b_id, v_creator_id, v_agency_b_user)
  returning id into v_rel_b_id;

  update public.agency_creator_relationships
  set status = 'cancelled'
  where id = v_rel_b_id;
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then
    raise exception 'Expected 1 row updated on cancel, got %', v_rows;
  end if;
  select status into v_status from public.agency_creator_relationships where id = v_rel_b_id;
  if v_status <> 'cancelled' then
    raise exception 'Expected cancelled status, got %', v_status;
  end if;

  -- Verify DELETE is blocked to preserve invitation history
  begin
    delete from public.agency_creator_relationships where id = v_rel_b_id;
    raise exception 'Expected insufficient_privilege on DELETE';
  exception when insufficient_privilege then
    null;
  end;

  select status into v_status from public.agency_creator_relationships where id = v_rel_b_id;
  if v_status <> 'cancelled' then
    raise exception 'Expected cancelled status after denied DELETE, got %', v_status;
  end if;

  -- Verify terminal state transition (cancelled -> accepted) is rejected
  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_id::text, 'role', 'authenticated')::text, true);
  begin
    update public.agency_creator_relationships
    set status = 'accepted'
    where id = v_rel_b_id;
    raise exception 'Expected invalid_parameter_value for cancelled -> accepted';
  exception when invalid_parameter_value then
    null;
  end;

  -- I) Agency A revokes accepted relationship, then can re-invite (preserving history)
  perform set_config('request.jwt.claims', json_build_object('sub', v_agency_a_user::text, 'role', 'authenticated')::text, true);
  update public.agency_creator_relationships
  set status = 'revoked'
  where id = v_rel_a_id;
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then
    raise exception 'Expected 1 row updated on revoke, got %', v_rows;
  end if;
  select status into v_status from public.agency_creator_relationships where id = v_rel_a_id;
  if v_status <> 'revoked' then
    raise exception 'Expected revoked status, got %', v_status;
  end if;

  insert into public.agency_creator_relationships (organization_id, creator_id, invited_by)
  values (v_org_a_id, v_creator_id, v_agency_a_user)
  returning id into v_rel_a_id;

  perform set_config('request.jwt.claims', json_build_object('sub', v_agency_viewer::text, 'role', 'authenticated')::text, true);
  update public.agency_creator_relationships
  set status = 'cancelled'
  where id = v_rel_a_id;
  get diagnostics v_rows = row_count;
  if v_rows <> 0 then
    raise exception 'Expected viewer cancellation to affect 0 rows, got %', v_rows;
  end if;
  select status into v_status from public.agency_creator_relationships where id = v_rel_a_id;
  if v_status <> 'pending' then
    raise exception 'Expected pending status after denied viewer cancellation, got %', v_status;
  end if;

  perform set_config('request.jwt.claims', json_build_object('sub', v_agency_legacy::text, 'role', 'authenticated')::text, true);
  update public.agency_creator_relationships
  set status = 'cancelled'
  where id = v_rel_a_id;
  get diagnostics v_rows = row_count;
  if v_rows <> 0 then
    raise exception 'Expected legacy member cancellation to affect 0 rows, got %', v_rows;
  end if;
  select status into v_status from public.agency_creator_relationships where id = v_rel_a_id;
  if v_status <> 'pending' then
    raise exception 'Expected pending status after denied legacy member cancellation, got %', v_status;
  end if;

  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_id::text, 'role', 'authenticated')::text, true);
  update public.agency_creator_relationships
  set status = 'accepted'
  where id = v_rel_a_id;
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then
    raise exception 'Expected 1 row updated on creator accept before revocation, got %', v_rows;
  end if;

  update public.agency_creator_relationships
  set status = 'revoked'
  where id = v_rel_a_id;
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then
    raise exception 'Expected 1 row updated on creator revocation, got %', v_rows;
  end if;
  select status into v_status from public.agency_creator_relationships where id = v_rel_a_id;
  if v_status <> 'revoked' then
    raise exception 'Expected revoked status after creator revocation, got %', v_status;
  end if;

  select count(*) into v_count
  from public.agency_creator_relationships
  where organization_id = v_org_a_id and creator_id = v_creator_id;
  if v_count <> 2 then
    raise exception 'Expected 2 historical rows for Org A, got %', v_count;
  end if;

  execute 'reset role';
end $$;

rollback;
