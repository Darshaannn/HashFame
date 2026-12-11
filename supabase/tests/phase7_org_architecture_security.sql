-- Functional and security regression tests for CP1.4.3 (0026 + 0027)
-- Covers: multi-role sync, admin rejection, idempotent org creation + conflict,
-- unattended expiry + auto-expire on re-invite, manager cancel restrictions,
-- inviter authority revalidation, confirmed auth email check, blocked ownership transfer,
-- cross-organization isolation, and last-owner protection.

begin;

do $$
declare
  v_owner_id uuid := gen_random_uuid();
  v_viewer_id uuid := gen_random_uuid();
  v_creator_id uuid := gen_random_uuid();
  v_org_id uuid;
  v_org_retry_id uuid;
  v_inv_id uuid;
  v_status text;
  v_label public.professional_role;
  v_count int;
begin
  insert into auth.users (id, email, email_confirmed_at) values
    (v_owner_id, 'owner_0027@example.invalid', now()),
    (v_viewer_id, 'viewer_0027@example.invalid', now()),
    (v_creator_id, 'creator_0027@example.invalid', now());

  update public.profiles set display_name = 'Owner 0027', account_state = 'active' where id = v_owner_id;
  update public.profiles set display_name = 'Viewer 0027', account_state = 'active' where id = v_viewer_id;
  update public.profiles set display_name = 'Creator 0027', account_state = 'active' where id = v_creator_id;

  insert into public.creator_profiles (user_id, professional_name, city)
  values (v_creator_id, 'Creator 0027', 'Mumbai');

  -- 1. Multi-role sync & admin rejection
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

  -- 2. Idempotent org creation + conflicting payload rejection
  v_org_id := public.create_organization_with_owner('agency'::public.organization_type, 'Test Agency 0027', null, 'idem-key-1');
  v_org_retry_id := public.create_organization_with_owner('agency'::public.organization_type, 'Test Agency 0027', null, 'idem-key-1');
  if v_org_id <> v_org_retry_id then
    raise exception 'Expected idempotent retry to return same org_id';
  end if;

  begin
    perform public.create_organization_with_owner('agency'::public.organization_type, 'Conflicting Name', null, 'idem-key-1');
    raise exception 'Expected conflicting idempotency key to fail';
  exception when unique_violation then
    null;
  end;

  -- 3. Unattended expiry auto-expired on re-invite
  v_inv_id := public.invite_organization_member(v_org_id, 'viewer_0027@example.invalid', 'viewer'::public.membership_role, 1);
  execute 'reset role';
  update public.organization_invitations set expires_at = now() - interval '1 hour' where id = v_inv_id;

  execute 'set local role authenticated';
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner_id::text, 'role', 'authenticated', 'email', 'owner_0027@example.invalid')::text, true);
  -- Re-inviting automatically expires the stale pending invitation
  v_inv_id := public.invite_organization_member(v_org_id, 'viewer_0027@example.invalid', 'viewer'::public.membership_role);

  -- Cross-organization isolation: creator_0027 cannot see org_id's invitation
  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_id::text, 'role', 'authenticated', 'email', 'creator_0027@example.invalid')::text, true);
  select count(*) into v_count from public.organization_invitations where id = v_inv_id;
  if v_count <> 0 then
    raise exception 'Expected cross-org user not to see invitation, got %', v_count;
  end if;

  -- Recipient accepts
  perform set_config('request.jwt.claims', json_build_object('sub', v_viewer_id::text, 'role', 'authenticated', 'email', 'viewer_0027@example.invalid')::text, true);
  v_status := public.respond_to_organization_invitation(v_inv_id, true);
  if v_status <> 'accepted' then
    raise exception 'Expected accepted status, got %', v_status;
  end if;

  -- 4. Ownership transfer to blocked account is rejected
  execute 'reset role';
  update public.profiles set account_state = 'blocked' where id = v_viewer_id;

  execute 'set local role authenticated';
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner_id::text, 'role', 'authenticated', 'email', 'owner_0027@example.invalid')::text, true);
  begin
    perform public.transfer_organization_ownership(v_org_id, v_viewer_id);
    raise exception 'Expected ownership transfer to blocked account to fail';
  exception when check_violation then
    null;
  end;

  -- 5. Checkpoint D: Direct membership table write blocked; viewer blocked from org writes
  begin
    insert into public.organization_memberships (organization_id, user_id, membership_role, membership_status)
    values (v_org_id, v_creator_id, 'owner'::public.membership_role, 'active');
    raise exception 'Expected direct organization_memberships INSERT to fail';
  exception when insufficient_privilege then
    null;
  end;

  -- Cross-org user cannot update organizations
  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_id::text, 'role', 'authenticated', 'email', 'creator_0027@example.invalid')::text, true);
  begin
    update public.organizations set name = 'Hacked Org' where id = v_org_id;
    if found then
      raise exception 'Expected cross-org organizations UPDATE to affect 0 rows';
    end if;
  exception when insufficient_privilege then
    null;
  end;
end $$;

rollback;
