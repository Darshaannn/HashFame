-- Functional SQL tests for 0032_campaign_collaboration_permissions.sql
-- Covers: structural checks, application submission/withdrawal, role-specific transitions,
-- capacity enforcement, duplicate/terminal guards, collaboration completion & deliverable
-- compatibility, identity immutability triggers, and participant reads.

begin;

-- 1. Structural checks
do $$
begin
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'campaign_applications' and policyname = 'applications_no_update'
  ) then
    raise exception 'applications_no_update policy missing';
  end if;

  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'collaborations' and policyname = 'collaborations_no_update'
  ) then
    raise exception 'collaborations_no_update policy missing';
  end if;

  if not exists (
    select 1 from pg_trigger t
    join pg_class c on t.tgrelid = c.oid
    join pg_namespace n on c.relnamespace = n.oid
    where n.nspname = 'public' and c.relname = 'campaign_applications' and t.tgname = 'campaign_applications_guard_identity'
  ) then
    raise exception 'campaign_applications_guard_identity trigger missing';
  end if;

  if not exists (
    select 1 from pg_trigger t
    join pg_class c on t.tgrelid = c.oid
    join pg_namespace n on c.relnamespace = n.oid
    where n.nspname = 'public' and c.relname = 'collaborations' and t.tgname = 'collaborations_guard_identity'
  ) then
    raise exception 'collaborations_guard_identity trigger missing';
  end if;
end $$;

-- 2. Functional & RLS tests
do $$
declare
  v_creator_1 uuid := gen_random_uuid();
  v_creator_2 uuid := gen_random_uuid();
  v_creator_3 uuid := gen_random_uuid();
  v_creator_4 uuid := gen_random_uuid();
  v_blocked_creator uuid := gen_random_uuid();
  v_org_owner uuid := gen_random_uuid();
  v_org_manager uuid := gen_random_uuid();
  v_org_editor uuid := gen_random_uuid();
  v_org_viewer uuid := gen_random_uuid();
  v_org_legacy uuid := gen_random_uuid();
  v_org_other uuid := gen_random_uuid();
  v_blocked_editor uuid := gen_random_uuid();
  v_dual_role_creator uuid := gen_random_uuid();
  v_org_a_id uuid := gen_random_uuid();
  v_org_b_id uuid := gen_random_uuid();
  v_campaign_id uuid;
  v_campaign_b_id uuid;
  v_app_1 uuid;
  v_app_2 uuid;
  v_app_3 uuid;
  v_app_4 uuid;
  v_app_dual uuid;
  v_app_res public.campaign_applications;
  v_collab_res public.collaborations;
  v_sub_res public.deliverable_submissions;
  v_collab_id uuid;
  v_from_status text;
  v_to_status text;
  v_count int;
begin
  -- Privileged fixture setup
  insert into auth.users (id, email)
  values
    (v_creator_1, 'p7_c1@example.invalid'),
    (v_creator_2, 'p7_c2@example.invalid'),
    (v_creator_3, 'p7_c3@example.invalid'),
    (v_creator_4, 'p7_c4@example.invalid'),
    (v_blocked_creator, 'p7_bc@example.invalid'),
    (v_org_owner, 'p7_owner@example.invalid'),
    (v_org_manager, 'p7_mgr@example.invalid'),
    (v_org_editor, 'p7_ed@example.invalid'),
    (v_org_viewer, 'p7_vw@example.invalid'),
    (v_org_legacy, 'p7_leg@example.invalid'),
    (v_org_other, 'p7_oth@example.invalid'),
    (v_blocked_editor, 'p7_bed@example.invalid'),
    (v_dual_role_creator, 'p7_dual@example.invalid');

  update public.profiles set display_name = 'Creator 1', account_state = 'active' where id = v_creator_1;
  update public.profiles set display_name = 'Creator 2', account_state = 'active' where id = v_creator_2;
  update public.profiles set display_name = 'Creator 3', account_state = 'active' where id = v_creator_3;
  update public.profiles set display_name = 'Creator 4', account_state = 'active' where id = v_creator_4;
  update public.profiles set display_name = 'Blocked Creator', account_state = 'blocked' where id = v_blocked_creator;
  update public.profiles set display_name = 'Org Owner', account_state = 'active' where id = v_org_owner;
  update public.profiles set display_name = 'Org Manager', account_state = 'active' where id = v_org_manager;
  update public.profiles set display_name = 'Org Editor', account_state = 'active' where id = v_org_editor;
  update public.profiles set display_name = 'Org Viewer', account_state = 'active' where id = v_org_viewer;
  update public.profiles set display_name = 'Org Legacy', account_state = 'active' where id = v_org_legacy;
  update public.profiles set display_name = 'Other Org', account_state = 'active' where id = v_org_other;
  update public.profiles set display_name = 'Blocked Editor', account_state = 'blocked' where id = v_blocked_editor;
  update public.profiles set display_name = 'Dual Role Creator', account_state = 'active' where id = v_dual_role_creator;

  insert into public.creator_profiles (user_id, professional_name)
  values
    (v_creator_1, 'Creator 1'),
    (v_creator_2, 'Creator 2'),
    (v_creator_3, 'Creator 3'),
    (v_creator_4, 'Creator 4'),
    (v_blocked_creator, 'Blocked Creator'),
    (v_dual_role_creator, 'Dual Role Creator');

  insert into public.organizations (id, name, type, created_by)
  values
    (v_org_a_id, 'P7 Brand A', 'brand', v_org_owner),
    (v_org_b_id, 'P7 Brand B', 'brand', v_org_other);

  insert into public.organization_memberships (organization_id, user_id, membership_role, membership_status)
  values
    (v_org_a_id, v_org_owner, 'owner', 'active'),
    (v_org_a_id, v_org_manager, 'manager', 'active'),
    (v_org_a_id, v_org_editor, 'editor', 'active'),
    (v_org_a_id, v_org_viewer, 'viewer', 'active'),
    (v_org_a_id, v_org_legacy, 'member', 'active'),
    (v_org_a_id, v_blocked_editor, 'editor', 'active'),
    (v_org_a_id, v_dual_role_creator, 'editor', 'active'),
    (v_org_b_id, v_org_other, 'owner', 'active');

  insert into public.campaigns (id, title, organization_id, created_by, description, status, creator_slots, budget_min, budget_max, content_deadline, application_deadline)
  values (gen_random_uuid(), 'P7 Live Campaign', v_org_a_id, v_org_owner, 'Live campaign description', 'live', 2, 100, 200, now() + interval '30 days', now() + interval '15 days')
  returning id into v_campaign_id;

  insert into public.campaigns (id, title, organization_id, created_by, description, status, creator_slots, budget_min, budget_max, content_deadline, application_deadline)
  values (gen_random_uuid(), 'P7 Other Campaign', v_org_b_id, v_org_other, 'Other campaign description', 'live', 1, 100, 200, now() + interval '30 days', now() + interval '15 days')
  returning id into v_campaign_b_id;

  -- Switch to authenticated role
  execute 'set local role authenticated';

  -- A) Creator 1 submits application (atomic initial history recorded by trigger)
  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_1::text, 'role', 'authenticated')::text, true);
  insert into public.campaign_applications (campaign_id, creator_id, pitch)
  values (v_campaign_id, v_creator_1, 'Creator 1 pitch with sufficient length for campaign application.')
  returning id into v_app_1;

  select count(*) into v_count
  from public.campaign_application_status_history
  where application_id = v_app_1
    and from_status is null
    and to_status = 'submitted'
    and changed_by = v_creator_1;
  if v_count <> 1 then
    raise exception 'Expected 1 atomic initial history record, got %', v_count;
  end if;

  -- B) Creator 1 withdraws own application via RPC; history records from_status = 'submitted'
  v_app_res := public.withdraw_campaign_application(v_app_1);
  if v_app_res.status is distinct from 'withdrawn' then
    raise exception 'Expected withdrawn status, got %', v_app_res.status;
  end if;
  select count(*) into v_count
  from public.campaign_application_status_history
  where application_id = v_app_1
    and from_status = 'submitted'
    and to_status = 'withdrawn'
    and changed_by = v_creator_1;
  if v_count <> 1 then
    raise exception 'Expected 1 submitted -> withdrawn history record, got %', v_count;
  end if;

  -- C) Org editor cannot transition withdrawn application (22023)
  perform set_config('request.jwt.claims', json_build_object('sub', v_org_editor::text, 'role', 'authenticated')::text, true);
  begin
    v_app_res := public.transition_campaign_application_status(v_app_1, 'selected', 'Should fail');
    raise exception 'Expected 22023 transitioning withdrawn application';
  exception when sqlstate '22023' then null;
  end;

  -- D) Creator 2 submits; unauthorized roles cannot transition
  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_2::text, 'role', 'authenticated')::text, true);
  insert into public.campaign_applications (campaign_id, creator_id, pitch)
  values (v_campaign_id, v_creator_2, 'Creator 2 pitch with sufficient length for campaign application.')
  returning id into v_app_2;

  -- Creator 2 cannot self-select (42501)
  begin
    v_app_res := public.transition_campaign_application_status(v_app_2, 'selected', 'Self select');
    raise exception 'Expected 42501 for creator self-selection';
  exception when sqlstate '42501' then null;
  end;

  -- Dual-role creator (creator + org editor) cannot self-select own application (42501)
  perform set_config('request.jwt.claims', json_build_object('sub', v_dual_role_creator::text, 'role', 'authenticated')::text, true);
  insert into public.campaign_applications (campaign_id, creator_id, pitch)
  values (v_campaign_id, v_dual_role_creator, 'Dual role creator pitch with sufficient length for campaign.')
  returning id into v_app_dual;
  begin
    v_app_res := public.transition_campaign_application_status(v_app_dual, 'selected', 'Dual role self select');
    raise exception 'Expected 42501 for dual-role creator self-selection';
  exception when sqlstate '42501' then null;
  end;

  -- Viewer, legacy member, other org, and blocked editor denied (42501)
  perform set_config('request.jwt.claims', json_build_object('sub', v_org_viewer::text, 'role', 'authenticated')::text, true);
  begin
    v_app_res := public.transition_campaign_application_status(v_app_2, 'shortlisted', 'Viewer');
    raise exception 'Expected 42501 for viewer';
  exception when sqlstate '42501' then null;
  end;

  perform set_config('request.jwt.claims', json_build_object('sub', v_org_legacy::text, 'role', 'authenticated')::text, true);
  begin
    v_app_res := public.transition_campaign_application_status(v_app_2, 'shortlisted', 'Legacy');
    raise exception 'Expected 42501 for legacy member';
  exception when sqlstate '42501' then null;
  end;

  perform set_config('request.jwt.claims', json_build_object('sub', v_org_other::text, 'role', 'authenticated')::text, true);
  begin
    v_app_res := public.transition_campaign_application_status(v_app_2, 'shortlisted', 'Other org');
    raise exception 'Expected 42501 for other org';
  exception when sqlstate '42501' then null;
  end;

  perform set_config('request.jwt.claims', json_build_object('sub', v_blocked_editor::text, 'role', 'authenticated')::text, true);
  begin
    v_app_res := public.transition_campaign_application_status(v_app_2, 'shortlisted', 'Blocked editor');
    raise exception 'Expected 42501 for blocked editor';
  exception when sqlstate '42501' then null;
  end;

  -- E) Blocked creator cannot submit (42501)
  perform set_config('request.jwt.claims', json_build_object('sub', v_blocked_creator::text, 'role', 'authenticated')::text, true);
  begin
    insert into public.campaign_applications (campaign_id, creator_id, pitch)
    values (v_campaign_id, v_blocked_creator, 'Blocked creator pitch with sufficient length.');
    raise exception 'Expected 42501 for blocked creator insert';
  exception when sqlstate '42501' then null;
  end;

  -- F) Direct UPDATE/DELETE on campaign_applications denied (42501)
  perform set_config('request.jwt.claims', json_build_object('sub', v_org_owner::text, 'role', 'authenticated')::text, true);
  begin
    update public.campaign_applications set status = 'selected' where id = v_app_2;
    raise exception 'Expected 42501 for direct application UPDATE';
  exception when sqlstate '42501' then null;
  end;

  -- G) Editor -> Manager -> Owner transitions & collaboration creation
  perform set_config('request.jwt.claims', json_build_object('sub', v_org_editor::text, 'role', 'authenticated')::text, true);
  v_app_res := public.transition_campaign_application_status(v_app_2, 'shortlisted', 'Editor shortlist');
  if v_app_res.status is distinct from 'shortlisted' then
    raise exception 'Expected shortlisted, got %', v_app_res.status;
  end if;

  perform set_config('request.jwt.claims', json_build_object('sub', v_org_owner::text, 'role', 'authenticated')::text, true);
  v_app_res := public.transition_campaign_application_status(v_app_2, 'selected', 'Owner select');
  if v_app_res.status is distinct from 'selected' then
    raise exception 'Expected selected, got %', v_app_res.status;
  end if;

  select id into v_collab_id from public.collaborations where application_id = v_app_2;
  if v_collab_id is null then
    raise exception 'Expected collaboration created on selection';
  end if;

  -- H) Duplicate selection denied (22023)
  begin
    v_app_res := public.transition_campaign_application_status(v_app_2, 'selected', 'Duplicate');
    raise exception 'Expected 22023 on duplicate selection';
  exception when sqlstate '22023' then null;
  end;

  -- I) Capacity enforcement (creator_slots = 2)
  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_3::text, 'role', 'authenticated')::text, true);
  insert into public.campaign_applications (campaign_id, creator_id, pitch)
  values (v_campaign_id, v_creator_3, 'Creator 3 pitch with sufficient length for campaign application.')
  returning id into v_app_3;

  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_4::text, 'role', 'authenticated')::text, true);
  insert into public.campaign_applications (campaign_id, creator_id, pitch)
  values (v_campaign_id, v_creator_4, 'Creator 4 pitch with sufficient length for campaign application.')
  returning id into v_app_4;

  perform set_config('request.jwt.claims', json_build_object('sub', v_org_manager::text, 'role', 'authenticated')::text, true);
  v_app_res := public.transition_campaign_application_status(v_app_3, 'selected', 'Slot 2');

  begin
    v_app_res := public.transition_campaign_application_status(v_app_4, 'selected', 'Over capacity');
    raise exception 'Expected 22023 when exceeding creator_slots';
  exception when sqlstate '22023' then null;
  end;

  -- J) Collaboration completion & deliverable compatibility
  -- Direct UPDATE on collaborations denied (42501)
  begin
    update public.collaborations set status = 'completed' where id = v_collab_id;
    raise exception 'Expected 42501 for direct collaboration UPDATE';
  exception when sqlstate '42501' then null;
  end;

  -- Cannot complete active collaboration (22023)
  begin
    v_collab_res := public.complete_collaboration(v_collab_id, 'Too early');
    raise exception 'Expected 22023 completing active collaboration';
  exception when sqlstate '22023' then null;
  end;

  -- Creator 2 submits deliverable v1, editor requests revision, creator 2 resubmits v2, editor approves v2
  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_2::text, 'role', 'authenticated')::text, true);
  v_sub_res := public.submit_deliverable_content(v_collab_id, 'Final Reel', 'https://example.com/reel_v1', 'Initial');

  perform set_config('request.jwt.claims', json_build_object('sub', v_org_editor::text, 'role', 'authenticated')::text, true);
  v_sub_res := public.review_deliverable_submission(v_sub_res.id, 'request_revision', 'Needs tweak');

  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_2::text, 'role', 'authenticated')::text, true);
  v_sub_res := public.submit_deliverable_content(v_collab_id, 'Final Reel', 'https://example.com/reel_v2', 'Revised');

  perform set_config('request.jwt.claims', json_build_object('sub', v_org_editor::text, 'role', 'authenticated')::text, true);
  v_sub_res := public.review_deliverable_submission(v_sub_res.id, 'approve', 'Approved');

  -- Viewer & creator cannot complete (42501)
  perform set_config('request.jwt.claims', json_build_object('sub', v_org_viewer::text, 'role', 'authenticated')::text, true);
  begin
    v_collab_res := public.complete_collaboration(v_collab_id, 'Viewer complete');
    raise exception 'Expected 42501 for viewer complete_collaboration';
  exception when sqlstate '42501' then null;
  end;

  -- Manager completes approved collaboration
  perform set_config('request.jwt.claims', json_build_object('sub', v_org_manager::text, 'role', 'authenticated')::text, true);
  v_collab_res := public.complete_collaboration(v_collab_id, 'All done');
  if v_collab_res.status is distinct from 'completed' then
    raise exception 'Expected completed status, got %', v_collab_res.status;
  end if;

  select count(*) into v_count
  from public.collaboration_status_history
  where collaboration_id = v_collab_id
    and from_status = 'approved'
    and to_status = 'completed'
    and changed_by = v_org_manager;
  if v_count <> 1 then
    raise exception 'Expected 1 approved -> completed history record by manager, got %', v_count;
  end if;

  -- Cannot complete already completed collaboration (22023)
  begin
    v_collab_res := public.complete_collaboration(v_collab_id, 'Again');
    raise exception 'Expected 22023 completing already completed collaboration';
  exception when sqlstate '22023' then null;
  end;

  -- K) Identity immutability triggers under privileged context
  execute 'reset role';
  begin
    update public.campaign_applications set creator_id = v_creator_3 where id = v_app_2;
    raise exception 'Expected 22023 on application creator_id reassignment';
  exception when sqlstate '22023' then null;
  end;

  begin
    update public.collaborations set organization_id = v_org_b_id where id = v_collab_id;
    raise exception 'Expected 22023 on collaboration organization_id reassignment';
  exception when sqlstate '22023' then null;
  end;
  execute 'set local role authenticated';

  -- L) Participant reads preserved
  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_2::text, 'role', 'authenticated')::text, true);
  select count(*) into v_count from public.collaborations where id = v_collab_id;
  if v_count <> 1 then
    raise exception 'Expected creator to read collaboration';
  end if;

  execute 'reset role';
end $$;

rollback;
