-- Functional SQL tests for 0031_deliverable_submission_permissions.sql
-- Covers: structural checks, creator-only submission, org owner/manager/editor review,
-- no self-approval, content immutability, collaboration_id immutability, version control,
-- blocked/inactive rejection, cross-org rejection.
-- Uses submit_deliverable_content and review_deliverable_submission RPCs as intended.

begin;

-- 1. Structural checks: table, RLS, policies, and trigger
do $$
begin
  if not exists (
    select 1 from pg_tables
    where schemaname = 'public' and tablename = 'deliverable_submissions'
  ) then
    raise exception 'deliverable_submissions table missing';
  end if;

  if not exists (
    select 1 from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relname = 'deliverable_submissions'
      and c.relrowsecurity = true
  ) then
    raise exception 'RLS not enabled on deliverable_submissions';
  end if;

  -- Verify new policies exist
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public'
      and tablename = 'deliverable_submissions'
      and policyname = 'deliverable_subs_insert'
  ) then
    raise exception 'deliverable_subs_insert policy missing';
  end if;

  if not exists (
    select 1 from pg_policies
    where schemaname = 'public'
      and tablename = 'deliverable_submissions'
      and policyname = 'deliverable_subs_update'
  ) then
    raise exception 'deliverable_subs_update policy missing';
  end if;

  -- Verify transition trigger exists
  if not exists (
    select 1 from pg_trigger t
    join pg_class c on t.tgrelid = c.oid
    join pg_namespace n on c.relnamespace = n.oid
    where n.nspname = 'public'
      and c.relname = 'deliverable_submissions'
      and t.tgname = 'deliverable_submissions_transition'
  ) then
    raise exception 'deliverable_submissions_transition trigger missing';
  end if;
end $$;

-- 2. Functional & RLS tests using RPCs as intended
do $$
declare
  v_creator_id uuid := gen_random_uuid();
  v_org_owner uuid := gen_random_uuid();
  v_org_manager uuid := gen_random_uuid();
  v_org_editor uuid := gen_random_uuid();
  v_org_viewer uuid := gen_random_uuid();
  v_org_legacy uuid := gen_random_uuid();
  v_org_other uuid := gen_random_uuid();
  v_org_a_id uuid := gen_random_uuid();
  v_org_b_id uuid := gen_random_uuid();
  v_campaign_id uuid;
  v_application_id uuid;
  v_collab_id uuid;
  v_collab_b_id uuid;
  v_submission_id uuid;
  v_count int;
  v_rows int;
  v_status text;
  v_result jsonb;
begin
  -- Seed auth.users
  insert into auth.users (id, email)
  values
    (v_creator_id, 'creator_deliv_test@example.invalid'),
    (v_org_owner, 'owner_deliv_test@example.invalid'),
    (v_org_manager, 'manager_deliv_test@example.invalid'),
    (v_org_editor, 'editor_deliv_test@example.invalid'),
    (v_org_viewer, 'viewer_deliv_test@example.invalid'),
    (v_org_legacy, 'legacy_deliv_test@example.invalid'),
    (v_org_other, 'other_deliv_test@example.invalid');

  update public.profiles
  set display_name = 'Test Creator', account_state = 'active'
  where id = v_creator_id;

  update public.profiles
  set display_name = 'Org Owner', account_state = 'active'
  where id = v_org_owner;

  update public.profiles
  set display_name = 'Org Manager', account_state = 'active'
  where id = v_org_manager;

  update public.profiles
  set display_name = 'Org Editor', account_state = 'active'
  where id = v_org_editor;

  update public.profiles
  set display_name = 'Org Viewer', account_state = 'active'
  where id = v_org_viewer;

  update public.profiles
  set display_name = 'Org Legacy', account_state = 'active'
  where id = v_org_legacy;

  update public.profiles
  set display_name = 'Other Org', account_state = 'active'
  where id = v_org_other;

  insert into public.creator_profiles (user_id, professional_name)
  values (v_creator_id, 'Test Creator');

  insert into public.organizations (id, name, type, created_by)
  values
    (v_org_a_id, 'Brand Org A', 'brand', v_org_owner),
    (v_org_b_id, 'Brand Org B', 'brand', v_org_other);

  insert into public.organization_memberships (organization_id, user_id, membership_role, membership_status)
  values
    (v_org_a_id, v_org_owner, 'owner', 'active'),
    (v_org_a_id, v_org_manager, 'manager', 'active'),
    (v_org_a_id, v_org_editor, 'editor', 'active'),
    (v_org_a_id, v_org_viewer, 'viewer', 'active'),
    (v_org_a_id, v_org_legacy, 'member', 'active'),
    (v_org_b_id, v_org_other, 'owner', 'active');

  -- Create campaign (requires created_by and description)
  insert into public.campaigns (id, title, organization_id, created_by, description, budget_min, budget_max, content_deadline)
  values (gen_random_uuid(), 'Test Campaign', v_org_a_id, v_org_owner, 'Test campaign description', 100, 200, now() + interval '30 days')
  returning id into v_campaign_id;

  -- Create application
  insert into public.campaign_applications (id, campaign_id, creator_id, status)
  values (gen_random_uuid(), v_campaign_id, v_creator_id, 'selected')
  returning id into v_application_id;

  -- Create collaboration (simulating RPC create)
  insert into public.collaborations (id, organization_id, campaign_id, application_id, creator_id, status)
  values (gen_random_uuid(), v_org_a_id, v_campaign_id, v_application_id, v_creator_id, 'active')
  returning id into v_collab_id;

  -- Switch to authenticated role as creator
  execute 'set local role authenticated';

  -- A) Creator can submit deliverable via RPC
  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_id::text, 'role', 'authenticated')::text, true);
  v_result := public.submit_deliverable_content(
    p_collaboration_id := v_collab_id,
    p_deliverable_title := 'Video Draft',
    p_content_link := 'https://example.com/video1',
    p_creator_notes := 'Initial submission'
  );
  v_submission_id := v_result->>'id';

  -- B) Creator CANNOT approve own submission via direct UPDATE (self-approval)
  begin
    update public.deliverable_submissions
    set status = 'approved'
    where id = v_submission_id;
    raise exception 'Expected exception when creator attempts self-approval via UPDATE';
  exception when insufficient_privilege then
    null;
  end;

  -- C) Owner can review (approve) submission via RPC
  perform set_config('request.jwt.claims', json_build_object('sub', v_org_owner::text, 'role', 'authenticated')::text, true);
  v_result := public.review_deliverable_submission(
    p_submission_id := v_submission_id,
    p_action := 'approve',
    p_feedback := 'Looks great!'
  );
  select status into v_status from public.deliverable_submissions where id = v_submission_id;
  if v_status <> 'approved' then
    raise exception 'Expected approved status, got %', v_status;
  end if;

  -- D) Manager can review (request revision) - reset to submitted first via creator resubmit
  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_id::text, 'role', 'authenticated')::text, true);
  -- Creator resubmits revision (new submission row via RPC)
  v_result := public.submit_deliverable_content(
    p_collaboration_id := v_collab_id,
    p_deliverable_title := 'Video Draft',
    p_content_link := 'https://example.com/video1_v2',
    p_creator_notes := 'Revised version'
  );
  v_submission_id := v_result->>'id';

  perform set_config('request.jwt.claims', json_build_object('sub', v_org_manager::text, 'role', 'authenticated')::text, true);
  v_result := public.review_deliverable_submission(
    p_submission_id := v_submission_id,
    p_action := 'request_revision',
    p_feedback := 'Needs more detail'
  );
  select status into v_status from public.deliverable_submissions where id = v_submission_id;
  if v_status <> 'revision_requested' then
    raise exception 'Expected revision_requested status, got %', v_status;
  end if;

  -- E) Editor can review - creator resubmits first
  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_id::text, 'role', 'authenticated')::text, true);
  v_result := public.submit_deliverable_content(
    p_collaboration_id := v_collab_id,
    p_deliverable_title := 'Video Draft',
    p_content_link := 'https://example.com/video1_v3',
    p_creator_notes := 'Second revision'
  );
  v_submission_id := v_result->>'id';

  perform set_config('request.jwt.claims', json_build_object('sub', v_org_editor::text, 'role', 'authenticated')::text, true);
  v_result := public.review_deliverable_submission(
    p_submission_id := v_submission_id,
    p_action := 'approve',
    p_feedback := 'Approved!'
  );
  select status into v_status from public.deliverable_submissions where id = v_submission_id;
  if v_status <> 'approved' then
    raise exception 'Expected approved status from editor, got %', v_status;
  end if;

  -- F) Viewer CANNOT review - creator resubmits first
  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_id::text, 'role', 'authenticated')::text, true);
  v_result := public.submit_deliverable_content(
    p_collaboration_id := v_collab_id,
    p_deliverable_title := 'Video Draft',
    p_content_link := 'https://example.com/video1_v4',
    p_creator_notes := 'Third revision'
  );
  v_submission_id := v_result->>'id';

  perform set_config('request.jwt.claims', json_build_object('sub', v_org_viewer::text, 'role', 'authenticated')::text, true);
  begin
    v_result := public.review_deliverable_submission(
      p_submission_id := v_submission_id,
      p_action := 'approve',
      p_feedback := 'Viewer approval attempt'
    );
    raise exception 'Expected exception when viewer attempts review via RPC';
  exception when sqlstate '42501' then
    null;
  end;

  select status into v_status from public.deliverable_submissions where id = v_submission_id;
  if v_status <> 'submitted' then
    raise exception 'Expected submitted status after denied viewer review, got %', v_status;
  end if;

  -- G) Legacy member CANNOT review
  perform set_config('request.jwt.claims', json_build_object('sub', v_org_legacy::text, 'role', 'authenticated')::text, true);
  begin
    v_result := public.review_deliverable_submission(
      p_submission_id := v_submission_id,
      p_action := 'approve',
      p_feedback := 'Legacy approval attempt'
    );
    raise exception 'Expected exception when legacy member attempts review via RPC';
  exception when sqlstate '42501' then
    null;
  end;

  select status into v_status from public.deliverable_submissions where id = v_submission_id;
  if v_status <> 'submitted' then
    raise exception 'Expected submitted status after denied legacy review, got %', v_status;
  end if;

  -- H) Other organisation CANNOT review
  perform set_config('request.jwt.claims', json_build_object('sub', v_org_other::text, 'role', 'authenticated')::text, true);
  begin
    v_result := public.review_deliverable_submission(
      p_submission_id := v_submission_id,
      p_action := 'approve',
      p_feedback := 'Other org approval attempt'
    );
    raise exception 'Expected exception when other org attempts review via RPC';
  exception when sqlstate '42501' then
    null;
  end;

  select status into v_status from public.deliverable_submissions where id = v_submission_id;
  if v_status <> 'submitted' then
    raise exception 'Expected submitted status after denied other-org review, got %', v_status;
  end if;

  -- I) Reviewer CANNOT modify creator-submitted content
  perform set_config('request.jwt.claims', json_build_object('sub', v_org_owner::text, 'role', 'authenticated')::text, true);
  begin
    update public.deliverable_submissions
    set content_link = 'https://hacked.example.com'
    where id = v_submission_id;
    raise exception 'Expected insufficient_privilege when reviewer modifies content_link';
  exception when insufficient_privilege then
    null;
  end;

  -- J) Collaboration_id cannot be reassigned
  begin
    update public.deliverable_submissions
    set collaboration_id = v_collab_b_id
    where id = v_submission_id;
    raise exception 'Expected check_violation when reassigning collaboration_id';
  exception when check_violation then
    null;
  end;

  -- K) Different creator CANNOT submit for collaboration they don't own
  insert into public.campaigns (id, title, organization_id, created_by, description, budget_min, budget_max, content_deadline)
  values (gen_random_uuid(), 'Other Campaign', v_org_b_id, v_org_other, 'Other campaign description', 100, 200, now() + interval '30 days')
  returning id into v_campaign_id;

  insert into public.campaign_applications (id, campaign_id, creator_id, status)
  values (gen_random_uuid(), v_campaign_id, v_creator_id, 'selected')
  returning id into v_application_id;

  -- Create a second creator
  declare
    v_creator_b_id uuid := gen_random_uuid();
  begin
    insert into auth.users (id, email)
    values (v_creator_b_id, 'creator_b_test@example.invalid');
    update public.profiles
    set display_name = 'Creator B', account_state = 'active'
    where id = v_creator_b_id;
    insert into public.creator_profiles (user_id, professional_name)
    values (v_creator_b_id, 'Creator B');
    insert into public.organization_memberships (organization_id, user_id, membership_role, membership_status)
    values (v_org_b_id, v_creator_b_id, 'member', 'active');

    insert into public.collaborations (id, organization_id, campaign_id, application_id, creator_id, status)
    values (gen_random_uuid(), v_org_b_id, v_campaign_id, v_application_id, v_creator_b_id, 'active')
    returning id into v_collab_b_id;
  end;

  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_id::text, 'role', 'authenticated')::text, true);
  begin
    v_result := public.submit_deliverable_content(
      p_collaboration_id := v_collab_b_id,
      p_deliverable_title := 'Other Video',
      p_content_link := 'https://example.com/other',
      p_creator_notes := 'Other submission'
    );
    raise exception 'Expected exception when creator submits to collaboration they do not own';
  exception when sqlstate '42501' then
    null;
  end;

  -- L) Blocked creator cannot submit
  update public.profiles
  set account_state = 'blocked'
  where id = v_creator_id;
  begin
    v_result := public.submit_deliverable_content(
      p_collaboration_id := v_collab_id,
      p_deliverable_title := 'Blocked Video',
      p_content_link := 'https://example.com/blocked',
      p_creator_notes := 'Blocked submission'
    );
    raise exception 'Expected exception when blocked creator submits';
  exception when sqlstate '42501' then
    null;
  end;
  update public.profiles
  set account_state = 'active'
  where id = v_creator_id;

  -- M) Blocked org member cannot review
  update public.profiles
  set account_state = 'blocked'
  where id = v_org_owner;
  begin
    v_result := public.review_deliverable_submission(
      p_submission_id := v_submission_id,
      p_action := 'approve',
      p_feedback := 'Blocked review'
    );
    raise exception 'Expected exception when blocked org owner reviews';
  exception when sqlstate '42501' then
    null;
  end;
  update public.profiles
  set account_state = 'active'
  where id = v_org_owner;

  -- N) Read access preserved for all participants
  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_id::text, 'role', 'authenticated')::text, true);
  select count(*) into v_count from public.deliverable_submissions where collaboration_id = v_collab_id;
  if v_count = 0 then
    raise exception 'Expected creator to read submissions';
  end if;

  perform set_config('request.jwt.claims', json_build_object('sub', v_org_owner::text, 'role', 'authenticated')::text, true);
  select count(*) into v_count from public.deliverable_submissions where collaboration_id = v_collab_id;
  if v_count = 0 then
    raise exception 'Expected org owner to read submissions';
  end if;

  perform set_config('request.jwt.claims', json_build_object('sub', v_org_editor::text, 'role', 'authenticated')::text, true);
  select count(*) into v_count from public.deliverable_submissions where collaboration_id = v_collab_id;
  if v_count = 0 then
    raise exception 'Expected org editor to read submissions';
  end if;

  perform set_config('request.jwt.claims', json_build_object('sub', v_org_viewer::text, 'role', 'authenticated')::text, true);
  select count(*) into v_count from public.deliverable_submissions where collaboration_id = v_collab_id;
  if v_count = 0 then
    raise exception 'Expected org viewer to read submissions';
  end if;

  execute 'reset role';
end $$;

rollback;