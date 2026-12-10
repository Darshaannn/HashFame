-- Functional and security regression tests for CP1.4.3 (0026 + 0027)
-- Covers: multi-role assignment, admin rejection, atomic org+owner creation,
-- last-owner protection, legacy 'member' as 'viewer', and viewer write-protection.

begin;

do $$
declare
  v_owner_id uuid := gen_random_uuid();
  v_viewer_id uuid := gen_random_uuid();
  v_creator_id uuid := gen_random_uuid();
  v_org_id uuid;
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

  -- 1. Multi-role assignment + admin rejection
  execute 'set local role authenticated';
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner_id::text, 'role', 'authenticated')::text, true);

  perform public.add_professional_role('creator'::public.professional_role, true);
  perform public.add_professional_role('agency'::public.professional_role, false);

  begin
    perform public.add_professional_role('admin'::public.professional_role, false);
    raise exception 'Expected admin self-assignment to fail';
  exception when insufficient_privilege then
    null;
  end;

  -- 2. Atomic org + owner creation
  v_org_id := public.create_organization_with_owner('agency'::public.organization_type, 'Test Agency 0027');

  -- 3. Last-owner protection
  execute 'reset role';
  begin
    delete from public.organization_memberships
    where organization_id = v_org_id and user_id = v_owner_id;
    raise exception 'Expected last-owner deletion to fail';
  exception when check_violation then
    null;
  end;

  -- 4. Legacy 'member' treated as 'viewer' and blocked from organizational writes
  insert into public.organization_memberships (organization_id, user_id, membership_role, membership_status)
  values (v_org_id, v_viewer_id, 'member'::public.membership_role, 'active');

  execute 'set local role authenticated';
  perform set_config('request.jwt.claims', json_build_object('sub', v_viewer_id::text, 'role', 'authenticated')::text, true);

  if not private.has_org_role(v_org_id, array['viewer']) then
    raise exception 'Expected legacy member to have viewer permission';
  end if;

  if private.has_org_role(v_org_id, array['owner', 'manager', 'editor']) then
    raise exception 'Expected legacy member NOT to have write permission';
  end if;
end $$;

rollback;
