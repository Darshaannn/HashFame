-- Functional SQL tests for 0031_deliverable_submission_permissions.sql
-- Covers: structural checks, RPC-only mutations, creator submission, org owner/manager/editor review,
-- no self-approval, no repeated review, no superseded version review, no completed/cancelled review,
-- no unauthorized cross-org review, content immutability, collaboration_id immutability,
-- blocked/inactive rejection, read access preservation.
-- Uses submit_deliverable_content and review_deliverable_submission RPCs as intended.

begin;

-- 1. Structural checks: table, RLS, policies, triggers, and RPC grants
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

  if not exists (
    select 1 from pg_policies
    where schemaname = 'public'
      and tablename = 'deliverable_submissions'
      and policyname = 'deliverable_subs_no_insert'
  ) then
    raise exception 'deliverable_subs_no_insert policy missing';
  end if;

  if not exists (
    select 1 from pg_policies
    where schemaname = 'public'
      and tablename = 'deliverable_submissions'
      and policyname = 'deliverable_subs_no_update'
  ) then
    raise exception 'deliverable_subs_no_update policy missing';
  end if;

  if not exists (
    select 1 from pg_trigger t
    join pg_class c on t.tgrelid = c.oid
    join pg_namespace n on c.relnamespace = n.oid
    where n.nspname = 'public'
      and c.relname = 'deliverable_submissions'
      and t.tgname = 'deliverable_submissions_guard_collab_id'
  ) then
    raise exception 'deliverable_submissions_guard_collab_id trigger missing';
  end if;

  if not exists (
    select 1 from information_schema.routine_privileges
    where routine_schema = 'public'
      and routine_name = 'submit_deliverable_content'
      and privilege_type = 'EXECUTE'
      and grantee = 'authenticated'
  ) then
    raise exception 'submit_deliverable_content execute grant missing';
  end if;

  if not exists (
    select 1 from information_schema.routine_privileges
    where routine_schema = 'public'
      and routine_name = 'review_deliverable_submission'
      and privilege_type = 'EXECUTE'
      and grantee = 'authenticated'
  ) then
    raise exception 'review_deliverable_submission execute grant missing';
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
  v_submission_id_v2 uuid;
  v_count int;
  v_rows int;
  v_status text;
  v_result jsonb;
  v_original_content_link text;
  v_creator_notes text;
  -- Second creator in Org B for cross-org tests
  v_creator_b_id uuid := gen_random_uuid();
  -- Dedicated blocked identities for isolated tests
  v_blocked_creator_id uuid := gen_random_uuid();
  v_blocked_reviewer_id uuid := gen_random_uuid();
  -- Dual-role creator (creator + org editor)
  v_dual_role_creator_id uuid := gen_random_uuid();
  -- Separate campaign/collab for Org B
  v_campaign_b_id uuid;
  v_application_b_id uuid;
begin
  -- Seed ALL auth.users (privileged, before role switch)
  insert into auth.users (id, email)
  values
    (v_creator_id, 'creator_deliv_test@example.invalid'),
    (v_org_owner, 'owner_deliv_test@example.invalid'),
    (v_org_manager, 'manager_deliv_test@example.invalid'),
    (v_org_editor, 'editor_deliv_test@example.invalid'),
    (v_org_viewer, 'viewer_deliv_test@example.invalid'),
    (v_org_legacy, 'legacy_deliv_test@example.invalid'),
    (v_org_other, 'other_deliv_test@example.invalid'),
    (v_creator_b_id, 'creator_b_test@example.invalid'),
    (v_blocked_creator_id, 'blocked_creator_test@example.invalid'),
    (v_blocked_reviewer_id, 'blocked_reviewer_test@example.invalid'),
    (v_dual_role_creator_id, 'dual_role_creator_test@example.invalid');

  -- Set profiles (privileged)
  update public.profiles set display_name = 'Test Creator', account_state = 'active' where id = v_creator_id;
  update public.profiles set display_name = 'Org Owner', account_state = 'active' where id = v_org_owner;
  update public.profiles set display_name = 'Org Manager', account_state = 'active' where id = v_org_manager;
  update public.profiles set display_name = 'Org Editor', account_state = 'active' where id = v_org_editor;
  update public.profiles set display_name = 'Org Viewer', account_state = 'active' where id = v_org_viewer;
  update public.profiles set display_name = 'Org Legacy', account_state = 'active' where id = v_org_legacy;
  update public.profiles set display_name = 'Other Org', account_state = 'active' where id = v_org_other;
  update public.profiles set display_name = 'Creator B', account_state = 'active' where id = v_creator_b_id;
  update public.profiles set display_name = 'Blocked Creator', account_state = 'blocked' where id = v_blocked_creator_id;
  update public.profiles set display_name = 'Blocked Reviewer', account_state = 'blocked' where id = v_blocked_reviewer_id;
  update public.profiles set display_name = 'Dual Role Creator', account_state = 'active' where id = v_dual_role_creator_id;

  -- Creator profiles (privileged)
  insert into public.creator_profiles (user_id, professional_name)
  values (v_creator_id, 'Test Creator');
  insert into public.creator_profiles (user_id, professional_name)
  values (v_creator_b_id, 'Creator B');
  insert into public.creator_profiles (user_id, professional_name)
  values (v_blocked_creator_id, 'Blocked Creator');
  insert into public.creator_profiles (user_id, professional_name)
  values (v_dual_role_creator_id, 'Dual Role Creator');

  -- Organizations (privileged)
  insert into public.organizations (id, name, type, created_by)
  values
    (v_org_a_id, 'Brand Org A', 'brand', v_org_owner),
    (v_org_b_id, 'Brand Org B', 'brand', v_org_other);

  -- Memberships (privileged)
  insert into public.organization_memberships (organization_id, user_id, membership_role, membership_status)
  values
    (v_org_a_id, v_org_owner, 'owner', 'active'),
    (v_org_a_id, v_org_manager, 'manager', 'active'),
    (v_org_a_id, v_org_editor, 'editor', 'active'),
    (v_org_a_id, v_org_viewer, 'viewer', 'active'),
    (v_org_a_id, v_org_legacy, 'member', 'active'),
    (v_org_b_id, v_org_other, 'owner', 'active'),
    (v_org_b_id, v_creator_b_id, 'member', 'active'),
    -- Dual-role: creator who is also an editor in Org A
    (v_org_a_id, v_dual_role_creator_id, 'editor', 'active'),
    -- Blocked reviewer has valid role
    (v_org_a_id, v_blocked_reviewer_id, 'editor', 'active');

  -- Campaign A in Org A (privileged)
  insert into public.campaigns (id, title, organization_id, created_by, description, budget_min, budget_max, content_deadline)
  values (gen_random_uuid(), 'Test Campaign', v_org_a_id, v_org_owner, 'Test campaign description', 100, 200, now() + interval '30 days')
  returning id into v_campaign_id;

  -- Application for Creator A (privileged)
  insert into public.campaign_applications (id, campaign_id, creator_id, status)
  values (gen_random_uuid(), v_campaign_id, v_creator_id, 'selected')
  returning id into v_application_id;

  -- Collaboration A for Creator A (privileged)
  insert into public.collaborations (id, organization_id, campaign_id, application_id, creator_id, status)
  values (gen_random_uuid(), v_org_a_id, v_campaign_id, v_application_id, v_creator_id, 'active')
  returning id into v_collab_id;

  -- Campaign B in Org B for cross-org tests (privileged)
  insert into public.campaigns (id, title, organization_id, created_by, description, budget_min, budget_max, content_deadline)
  values (gen_random_uuid(), 'Other Campaign', v_org_b_id, v_org_other, 'Other campaign description', 100, 200, now() + interval '30 days')
  returning id into v_campaign_b_id;

  -- Application for Creator B (privileged)
  insert into public.campaign_applications (id, campaign_id, creator_id, status)
  values (gen_random_uuid(), v_campaign_b_id, v_creator_b_id, 'selected')
  returning id into v_application_b_id;

  -- Collaboration B for Creator B in Org B (privileged)
  insert into public.collaborations (id, organization_id, campaign_id, application_id, creator_id, status)
  values (gen_random_uuid(), v_org_b_id, v_campaign_b_id, v_application_b_id, v_creator_b_id, 'active')
  returning id into v_collab_b_id;

  -- Switch to authenticated role
  execute 'set local role authenticated';

  -- A) Creator can submit deliverable via RPC (returns public.deliverable_submissions record)
  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_id::text, 'role', 'authenticated')::text, true);
  v_result := public.submit_deliverable_content(
    p_collaboration_id := v_collab_id,
    p_deliverable_title := 'Video Draft',
    p_content_link := 'https://example.com/video1',
    p_creator_notes := 'Initial submission'
  );
  v_submission_id := v_result->>'id';
  v_creator_notes := v_result->>'creator_notes';
  v_original_content_link := v_result->>'content_link';

  -- B) Direct INSERT by creator is denied (SQLSTATE 42501 - no privilege)
  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_id::text, 'role', 'authenticated')::text, true);
  begin
    insert into public.deliverable_submissions (collaboration_id, deliverable_title, content_link, status, version)
    values (v_collab_id, 'Direct Insert', 'https://example.com/direct', 'submitted', 1);
    raise exception 'Expected SQLSTATE 42501 for direct INSERT by creator';
  exception when sqlstate '42501' then
    null;
  end;

  -- C) Direct UPDATE by creator is denied (SQLSTATE 42501 - no privilege)
  begin
    update public.deliverable_submissions
    set status = 'approved'
    where id = v_submission_id;
    raise exception 'Expected SQLSTATE 42501 for direct UPDATE by creator';
  exception when sqlstate '42501' then
    null;
  end;
  -- Verify status unchanged via authorized observer
  perform set_config('request.jwt.claims', json_build_object('sub', v_org_owner::text, 'role', 'authenticated')::text, true);
  select status into v_status from public.deliverable_submissions where id = v_submission_id;
  if v_status is distinct from 'submitted' then
    raise exception 'Expected status submitted after denied direct UPDATE, got %', v_status;
  end if;

  -- D) Direct DELETE by creator is denied (SQLSTATE 42501 - no privilege)
  begin
    delete from public.deliverable_submissions where id = v_submission_id;
    raise exception 'Expected SQLSTATE 42501 for direct DELETE by creator';
  exception when sqlstate '42501' then
    null;
  end;
  -- Verify submission still exists
  select count(*) into v_count from public.deliverable_submissions where id = v_submission_id;
  if v_count <> 1 then
    raise exception 'Expected submission to persist after denied DELETE, count = %', v_count;
  end if;

  -- E) Owner can review (approve) submission via RPC
  perform set_config('request.jwt.claims', json_build_object('sub', v_org_owner::text, 'role', 'authenticated')::text, true);
  v_result := public.review_deliverable_submission(
    p_submission_id := v_submission_id,
    p_action := 'approve',
    p_feedback := 'Looks great!'
  );
  -- v_result is public.deliverable_submissions composite record; extract via jsonb
  select status into v_status from public.deliverable_submissions where id = v_submission_id;
  if v_status is distinct from 'approved' then
    raise exception 'Expected approved status, got %', v_status;
  end if;

  -- F) Manager can review (request revision) - creator resubmits new version
  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_id::text, 'role', 'authenticated')::text, true);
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
  if v_status is distinct from 'revision_requested' then
    raise exception 'Expected revision_requested status, got %', v_status;
  end if;

  -- G) Editor can review - creator resubmits first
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
  if v_status is distinct from 'approved' then
    raise exception 'Expected approved status from editor, got %', v_status;
  end if;

  -- H) Viewer CANNOT review via RPC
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
  if v_status is distinct from 'submitted' then
    raise exception 'Expected submitted status after denied viewer review, got %', v_status;
  end if;

  -- I) Legacy member CANNOT review via RPC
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
  if v_status is distinct from 'submitted' then
    raise exception 'Expected submitted status after denied legacy review, got %', v_status;
  end if;

  -- J) Other organisation CANNOT review via RPC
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
  if v_status is distinct from 'submitted' then
    raise exception 'Expected submitted status after denied other-org review, got %', v_status;
  end if;

  -- K) Creator self-review denied (creator attempts to review their own submission)
  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_id::text, 'role', 'authenticated')::text, true);
  v_result := public.submit_deliverable_content(
    p_collaboration_id := v_collab_id,
    p_deliverable_title := 'Video Draft',
    p_content_link := 'https://example.com/video1_v5',
    p_creator_notes := 'Another revision'
  );
  v_submission_id := v_result->>'id';

  -- Same creator attempts to review (self-review prevention)
  begin
    v_result := public.review_deliverable_submission(
      p_submission_id := v_submission_id,
      p_action := 'approve',
      p_feedback := 'Self approval'
    );
    raise exception 'Expected exception when creator attempts self-review';
  exception when sqlstate '42501' then
    null;
  end;

  select status into v_status from public.deliverable_submissions where id = v_submission_id;
  if v_status is distinct from 'submitted' then
    raise exception 'Expected submitted status after denied self-review, got %', v_status;
  end if;

  -- L) Dual-role creator (creator + org editor) CANNOT self-review
  -- Create a collaboration where the creator is also an editor in the org
  perform set_config('request.jwt.claims', json_build_object('sub', v_dual_role_creator_id::text, 'role', 'authenticated')::text, true);
  v_result := public.submit_deliverable_content(
    p_collaboration_id := v_collab_id,
    p_deliverable_title := 'Dual Role Video',
    p_content_link := 'https://example.com/dual_role',
    p_creator_notes := 'Dual role submission'
  );
  v_submission_id := v_result->>'id';

  -- Same dual-role creator attempts to review (self-review prevention applies despite editor role)
  begin
    v_result := public.review_deliverable_submission(
      p_submission_id := v_submission_id,
      p_action := 'approve',
      p_feedback := 'Self approval dual role'
    );
    raise exception 'Expected exception when dual-role creator attempts self-review';
  exception when sqlstate '42501' then
    null;
  end;

  select status into v_status from public.deliverable_submissions where id = v_submission_id;
  if v_status is distinct from 'submitted' then
    raise exception 'Expected submitted status after denied dual-role self-review, got %', v_status;
  end if;

  -- M) Different creator CANNOT submit for collaboration they don't own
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

  -- N) Blocked creator cannot submit (dedicated pre-created blocked identity)
  perform set_config('request.jwt.claims', json_build_object('sub', v_blocked_creator_id::text, 'role', 'authenticated')::text, true);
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

  -- O) Blocked org member cannot review (dedicated pre-created blocked reviewer with valid org role)
  -- First, create a fresh submission to review
  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_id::text, 'role', 'authenticated')::text, true);
  v_result := public.submit_deliverable_content(
    p_collaboration_id := v_collab_id,
    p_deliverable_title := 'Blocked Review Test',
    p_content_link := 'https://example.com/blocked_review',
    p_creator_notes := 'Test blocked reviewer'
  );
  v_submission_id := v_result->>'id';

  -- Now test blocked reviewer
  perform set_config('request.jwt.claims', json_build_object('sub', v_blocked_reviewer_id::text, 'role', 'authenticated')::text, true);
  begin
    v_result := public.review_deliverable_submission(
      p_submission_id := v_submission_id,
      p_action := 'approve',
      p_feedback := 'Blocked review'
    );
    raise exception 'Expected exception when blocked org member reviews';
  exception when sqlstate '42501' then
    null;
  end;

  select status into v_status from public.deliverable_submissions where id = v_submission_id;
  if v_status is distinct from 'submitted' then
    raise exception 'Expected submitted status after blocked reviewer rejection, got %', v_status;
  end if;

  -- P) No repeated review of already reviewed submission
  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_id::text, 'role', 'authenticated')::text, true);
  v_result := public.submit_deliverable_content(
    p_collaboration_id := v_collab_id,
    p_deliverable_title := 'Video Draft',
    p_content_link := 'https://example.com/video1_v6',
    p_creator_notes := 'Final version'
  );
  v_submission_id := v_result->>'id';

  perform set_config('request.jwt.claims', json_build_object('sub', v_org_owner::text, 'role', 'authenticated')::text, true);
  v_result := public.review_deliverable_submission(
    p_submission_id := v_submission_id,
    p_action := 'approve',
    p_feedback := 'First approval'
  );
  select status into v_status from public.deliverable_submissions where id = v_submission_id;
  if v_status is distinct from 'approved' then
    raise exception 'Expected approved after first review, got %', v_status;
  end if;

  -- Second review attempt on same submission by same authorized reviewer
  begin
    v_result := public.review_deliverable_submission(
      p_submission_id := v_submission_id,
      p_action := 'request_revision',
      p_feedback := 'Second review attempt'
    );
    raise exception 'Expected exception on repeated review';
  exception when sqlstate '22023' then
    null;
  end;

  -- Q) No review of superseded version (two submitted versions, older one unreviewed)
  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_id::text, 'role', 'authenticated')::text, true);
  v_result := public.submit_deliverable_content(
    p_collaboration_id := v_collab_id,
    p_deliverable_title := 'Superseded Test',
    p_content_link := 'https://example.com/superseded_v1',
    p_creator_notes := 'First version'
  );
  v_submission_id := v_result->>'id';

  -- Submit second version (supersedes first)
  v_result := public.submit_deliverable_content(
    p_collaboration_id := v_collab_id,
    p_deliverable_title := 'Superseded Test',
    p_content_link := 'https://example.com/superseded_v2',
    p_creator_notes := 'Second version supersedes first'
  );
  v_submission_id_v2 := v_result->>'id';

  -- Try to review the old version (v1) which is now superseded, as authorized reviewer
  perform set_config('request.jwt.claims', json_build_object('sub', v_org_owner::text, 'role', 'authenticated')::text, true);
  begin
    v_result := public.review_deliverable_submission(
      p_submission_id := v_submission_id,
      p_action := 'approve',
      p_feedback := 'Review superseded'
    );
    raise exception 'Expected exception when reviewing superseded version';
  exception when sqlstate '22023' then
    null;
  end;

  -- R) No review of completed collaboration
  -- Create new collaboration, submit, approve, complete, then try to review
  declare
    v_completed_collab_id uuid;
    v_completed_sub_id uuid;
  begin
    insert into public.collaborations (id, organization_id, campaign_id, application_id, creator_id, status)
    values (gen_random_uuid(), v_org_a_id, v_campaign_id, v_application_id, v_creator_id, 'active')
    returning id into v_completed_collab_id;

    perform set_config('request.jwt.claims', json_build_object('sub', v_creator_id::text, 'role', 'authenticated')::text, true);
    v_result := public.submit_deliverable_content(
      p_collaboration_id := v_completed_collab_id,
      p_deliverable_title := 'Completed Video',
      p_content_link := 'https://example.com/completed',
      p_creator_notes := 'For completion test'
    );
    v_completed_sub_id := v_result->>'id';

    perform set_config('request.jwt.claims', json_build_object('sub', v_org_owner::text, 'role', 'authenticated')::text, true);
    v_result := public.review_deliverable_submission(
      p_submission_id := v_completed_sub_id,
      p_action := 'approve',
      p_feedback := 'Approved for completion'
    );

    -- Complete the collaboration via RPC (requires org member)
    perform public.complete_collaboration(v_completed_collab_id, 'All deliverables approved');

    -- Try to review after completion as authorized reviewer
    begin
      v_result := public.review_deliverable_submission(
        p_submission_id := v_completed_sub_id,
        p_action := 'request_revision',
        p_feedback := 'Post-completion review'
      );
      raise exception 'Expected exception when reviewing completed collaboration';
    exception when sqlstate '22023' then
      null;
    end;
  end;

  -- S) No review of cancelled collaboration
  declare
    v_cancelled_collab_id uuid;
    v_cancelled_sub_id uuid;
  begin
    -- Cancel requires org member; create a fresh collaboration
    insert into public.collaborations (id, organization_id, campaign_id, application_id, creator_id, status)
    values (gen_random_uuid(), v_org_a_id, v_campaign_id, v_application_id, v_creator_id, 'active')
    returning id into v_cancelled_collab_id;

    perform set_config('request.jwt.claims', json_build_object('sub', v_creator_id::text, 'role', 'authenticated')::text, true);
    v_result := public.submit_deliverable_content(
      p_collaboration_id := v_cancelled_collab_id,
      p_deliverable_title := 'Cancelled Video',
      p_content_link := 'https://example.com/cancelled',
      p_creator_notes := 'For cancellation test'
    );
    v_cancelled_sub_id := v_result->>'id';

    -- Cancel the collaboration directly (org owner)
    perform set_config('request.jwt.claims', json_build_object('sub', v_org_owner::text, 'role', 'authenticated')::text, true);
    update public.collaborations
    set status = 'cancelled',
        cancelled_at = now(),
        cancellation_reason = 'Test cancellation'
    where id = v_cancelled_collab_id;

    -- Try to review after cancellation as authorized reviewer
    begin
      v_result := public.review_deliverable_submission(
        p_submission_id := v_cancelled_sub_id,
        p_action := 'approve',
        p_feedback := 'Post-cancellation review'
      );
      raise exception 'Expected exception when reviewing cancelled collaboration';
    exception when sqlstate '22023' then
      null;
    end;
  end;

  -- T) Reviewer CANNOT modify creator-submitted content via direct UPDATE (SQLSTATE 42501)
  perform set_config('request.jwt.claims', json_build_object('sub', v_org_owner::text, 'role', 'authenticated')::text, true);
  select content_link into v_original_content_link from public.deliverable_submissions where id = v_submission_id;
  begin
    update public.deliverable_submissions
    set content_link = 'https://hacked.example.com'
    where id = v_submission_id;
    raise exception 'Expected SQLSTATE 42501 for direct UPDATE by reviewer';
  exception when sqlstate '42501' then
    null;
  end;
  -- Verify content unchanged via authorized observer
  select content_link into v_original_content_link from public.deliverable_submissions where id = v_submission_id;
  if v_original_content_link = 'https://hacked.example.com' then
    raise exception 'Reviewer direct UPDATE should not persist content change';
  end if;

  -- U) Collaboration_id cannot be reassigned - trigger raises 22023
  begin
    update public.deliverable_submissions
    set collaboration_id = v_collab_b_id
    where id = v_submission_id;
    raise exception 'Expected exception when reassigning collaboration_id';
  exception when sqlstate '22023' then
    null;
  end;

  -- V) Read access preserved for all participants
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