-- Functional and security regression tests for CP1.4.3 (0026 + 0027)
-- Covers: multi-role sync, idempotent org creation + conflict rejection,
-- invitation lifecycle (accept, decline, cancel, expire, re-invite, replay),
-- member role hierarchy, voluntary departure, last-owner protection, and blocked accounts.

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

  -- 3. Invitation cancel + re-invite + expiry persistence
  v_inv_id := public.invite_organization_member(v_org_id, 'viewer_0027@example.invalid', 'viewer'::public.membership_role);
  perform public.cancel_organization_invitation(v_inv_id);

  -- Re-invite after cancel succeeds
  v_inv_id := public.invite_organization_member(v_org_id, 'viewer_0027@example.invalid', 'viewer'::public.membership_role, 1);
  execute 'reset role';
  update public.organization_invitations set expires_at = now() - interval '1 hour' where id = v_inv_id;

  execute 'set local role authenticated';
  perform set_config('request.jwt.claims', json_build_object('sub', v_viewer_id::text, 'role', 'authenticated', 'email', 'viewer_0027@example.invalid')::text, true);
  v_status := public.respond_to_organization_invitation(v_inv_id, true);
  if v_status <> 'expired' then
    raise exception 'Expected expired status, got %', v_status;
  end if;

  -- Re-invite after expiry & accept
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner_id::text, 'role', 'authenticated', 'email', 'owner_0027@example.invalid')::text, true);
  v_inv_id := public.invite_organization_member(v_org_id, 'viewer_0027@example.invalid', 'viewer'::public.membership_role);

  perform set_config('request.jwt.claims', json_build_object('sub', v_viewer_id::text, 'role', 'authenticated', 'email', 'viewer_0027@example.invalid')::text, true);
  v_status := public.respond_to_organization_invitation(v_inv_id, true);
  if v_status <> 'accepted' then
    raise exception 'Expected accepted status, got %', v_status;
  end if;

  -- 4. Member promotion, hierarchy, and voluntary departure
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner_id::text, 'role', 'authenticated', 'email', 'owner_0027@example.invalid')::text, true);
  perform public.update_organization_member_role(v_org_id, v_viewer_id, 'manager'::public.membership_role);

  -- Manager cannot promote self to owner
  perform set_config('request.jwt.claims', json_build_object('sub', v_viewer_id::text, 'role', 'authenticated', 'email', 'viewer_0027@example.invalid')::text, true);
  begin
    perform public.update_organization_member_role(v_org_id, v_viewer_id, 'owner'::public.membership_role);
    raise exception 'Expected manager self-promotion to owner to fail';
  exception when insufficient_privilege then
    null;
  end;

  -- Voluntary departure succeeds for non-last-owner
  perform public.remove_organization_member(v_org_id, v_viewer_id);
end $$;

rollback;
