-- Functional and security regression tests for CP1.4.3 (0026 + 0027)
-- Covers: multi-role sync, idempotent org creation, team invitations,
-- ownership transfer, last-owner protection, viewer write-blocking, and delegation.

begin;

do $$
declare
  v_owner_id uuid := gen_random_uuid();
  v_viewer_id uuid := gen_random_uuid();
  v_creator_id uuid := gen_random_uuid();
  v_org_id uuid;
  v_org_retry_id uuid;
  v_org2_id uuid;
  v_inv_id uuid;
  v_del_id uuid;
  v_label text;
begin
  insert into auth.users (id, email) values
    (v_owner_id, 'owner_0027@example.invalid'),
    (v_viewer_id, 'viewer_0027@example.invalid'),
    (v_creator_id, 'creator_0027@example.invalid');

  update public.profiles set display_name = 'Owner 0027', account_state = 'active' where id = v_owner_id;
  update public.profiles set display_name = 'Viewer 0027', account_state = 'active' where id = v_viewer_id;
  update public.profiles set display_name = 'Creator 0027', account_state = 'active' where id = v_creator_id;

  insert into public.creator_profiles (user_id, professional_name, city)
  values (v_creator_id, 'Creator 0027', 'Mumbai');

  -- 1. Multi-role assignment, primary_role_label sync, and admin rejection
  execute 'set local role authenticated';
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner_id::text, 'role', 'authenticated', 'email', 'owner_0027@example.invalid')::text, true);

  perform public.add_professional_role('creator'::public.professional_role, true);
  perform public.add_professional_role('agency'::public.professional_role, false);
  perform public.switch_primary_professional_role('agency'::public.professional_role);

  select primary_role_label into v_label from public.profiles where id = v_owner_id;
  if v_label <> 'agency' then
    raise exception 'Expected primary_role_label to sync to agency, got %', v_label;
  end if;

  begin
    perform public.add_professional_role('admin'::public.professional_role, false);
    raise exception 'Expected admin self-assignment to fail';
  exception when insufficient_privilege then
    null;
  end;

  -- 2. Idempotent, atomic org + owner creation
  v_org_id := public.create_organization_with_owner('agency'::public.organization_type, 'Test Agency 0027', null, 'idem-key-1');
  v_org_retry_id := public.create_organization_with_owner('agency'::public.organization_type, 'Test Agency 0027', null, 'idem-key-1');
  if v_org_id <> v_org_retry_id then
    raise exception 'Expected idempotent retry to return same org_id';
  end if;
  v_org2_id := public.create_organization_with_owner('agency'::public.organization_type, 'Second Agency 0027', null, 'idem-key-2');
  if v_org2_id = v_org_id then
    raise exception 'Expected distinct idempotency key to create second org';
  end if;

  -- 3. Team invitation lifecycle + wrong-recipient & replay protection
  v_inv_id := public.invite_organization_member(v_org_id, 'viewer_0027@example.invalid', 'editor'::public.membership_role);

  -- Wrong recipient cannot accept
  begin
    perform public.respond_to_organization_invitation(v_inv_id, true);
    raise exception 'Expected wrong-recipient acceptance to fail';
  exception when insufficient_privilege then
    null;
  end;

  -- Correct recipient accepts
  perform set_config('request.jwt.claims', json_build_object('sub', v_viewer_id::text, 'role', 'authenticated', 'email', 'viewer_0027@example.invalid')::text, true);
  perform public.respond_to_organization_invitation(v_inv_id, true);

  -- Replay fails
  begin
    perform public.respond_to_organization_invitation(v_inv_id, true);
    raise exception 'Expected invitation replay to fail';
  exception when insufficient_privilege then
    null;
  end;

  -- 4. Ownership transfer & last-owner protection
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner_id::text, 'role', 'authenticated', 'email', 'owner_0027@example.invalid')::text, true);
  perform public.transfer_organization_ownership(v_org_id, v_viewer_id);

  execute 'reset role';
  begin
    delete from public.organization_memberships
    where organization_id = v_org_id and user_id = v_viewer_id;
    raise exception 'Expected last-owner deletion to fail';
  exception when check_violation then
    null;
  end;

  -- 5. Legacy 'member' blocked from actual organizational INSERT
  update public.organization_memberships
  set membership_role = 'member'::public.membership_role
  where organization_id = v_org_id and user_id = v_owner_id;

  execute 'set local role authenticated';
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner_id::text, 'role', 'authenticated', 'email', 'owner_0027@example.invalid')::text, true);
  begin
    insert into public.agency_creator_relationships (organization_id, creator_id, invited_by, status)
    values (v_org_id, v_creator_id, v_owner_id, 'pending');
    raise exception 'Expected legacy member INSERT into agency_creator_relationships to fail';
  exception when insufficient_privilege then
    null;
  end;

  -- 6. Independent creator delegation & revocation
  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_id::text, 'role', 'authenticated', 'email', 'creator_0027@example.invalid')::text, true);
  v_del_id := public.grant_creator_delegation(v_owner_id, null, array['campaigns']::text[], null);
  perform public.revoke_creator_delegation(v_del_id);
end $$;

rollback;
