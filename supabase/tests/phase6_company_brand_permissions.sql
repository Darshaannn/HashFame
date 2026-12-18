-- Functional SQL tests for 0030_company_brand_permissions.sql
-- Covers: structural checks, owner/manager write access, editor/viewer/legacy read-only,
-- organisation_id immutability, owner/admin delete, cross-org rejection, blocked account rejection.

begin;

-- 1. Structural checks: table, RLS, and policies
do $$
begin
  if not exists (
    select 1 from pg_tables
    where schemaname = 'public' and tablename = 'company_brands'
  ) then
    raise exception 'company_brands table missing';
  end if;

  if not exists (
    select 1 from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relname = 'company_brands'
      and c.relrowsecurity = true
  ) then
    raise exception 'RLS not enabled on company_brands';
  end if;

  if not exists (
    select 1 from pg_policies
    where schemaname = 'public'
      and tablename = 'company_brands'
      and policyname = 'company_brands_insert'
  ) then
    raise exception 'company_brands_insert policy missing';
  end if;

  if not exists (
    select 1 from pg_policies
    where schemaname = 'public'
      and tablename = 'company_brands'
      and policyname = 'company_brands_update'
  ) then
    raise exception 'company_brands_update policy missing';
  end if;

  if not exists (
    select 1 from pg_policies
    where schemaname = 'public'
      and tablename = 'company_brands'
      and policyname = 'company_brands_delete'
  ) then
    raise exception 'company_brands_delete policy missing';
  end if;

  if exists (
    select 1 from pg_policies
    where schemaname = 'public'
      and tablename = 'company_brands'
      and policyname = 'company_brands_write'
  ) then
    raise exception 'company_brands_write policy should have been dropped';
  end if;
end $$;

-- 2. Functional & RLS tests
do $$
declare
  v_owner_id uuid := gen_random_uuid();
  v_manager_id uuid := gen_random_uuid();
  v_editor_id uuid := gen_random_uuid();
  v_viewer_id uuid := gen_random_uuid();
  v_legacy_id uuid := gen_random_uuid();
  v_blocked_owner_id uuid := gen_random_uuid();
  v_cross_org_user_id uuid := gen_random_uuid();
  v_org_a_id uuid := gen_random_uuid();
  v_org_b_id uuid := gen_random_uuid();
  v_org_c_id uuid := gen_random_uuid();
  v_brand_id uuid;
  v_count int;
  v_rows int;
  v_saved_industry text;
  v_check_industry text;
begin
  -- Seed all auth.users (privileged, before role switch)
  insert into auth.users (id, email)
  values
    (v_owner_id, 'owner_test@example.invalid'),
    (v_manager_id, 'manager_test@example.invalid'),
    (v_editor_id, 'editor_test@example.invalid'),
    (v_viewer_id, 'viewer_test@example.invalid'),
    (v_legacy_id, 'legacy_test@example.invalid'),
    (v_blocked_owner_id, 'blocked_owner_test@example.invalid'),
    (v_cross_org_user_id, 'cross_org_test@example.invalid');

  -- Set profiles (privileged)
  update public.profiles set display_name = 'Test Owner', account_state = 'active' where id = v_owner_id;
  update public.profiles set display_name = 'Test Manager', account_state = 'active' where id = v_manager_id;
  update public.profiles set display_name = 'Test Editor', account_state = 'active' where id = v_editor_id;
  update public.profiles set display_name = 'Test Viewer', account_state = 'active' where id = v_viewer_id;
  update public.profiles set display_name = 'Test Legacy', account_state = 'active' where id = v_legacy_id;
  update public.profiles set display_name = 'Blocked Owner', account_state = 'blocked' where id = v_blocked_owner_id;
  update public.profiles set display_name = 'Cross Org User', account_state = 'active' where id = v_cross_org_user_id;

  -- Create organizations (privileged)
  insert into public.organizations (id, name, type, created_by)
  values
    (v_org_a_id, 'Brand Org A', 'brand', v_owner_id),
    (v_org_b_id, 'Brand Org B', 'brand', v_owner_id),
    (v_org_c_id, 'Brand Org C', 'brand', v_cross_org_user_id);

  -- Create memberships (privileged)
  insert into public.organization_memberships (organization_id, user_id, membership_role, membership_status)
  values
    (v_org_a_id, v_owner_id, 'owner', 'active'),
    (v_org_a_id, v_manager_id, 'manager', 'active'),
    (v_org_a_id, v_editor_id, 'editor', 'active'),
    (v_org_a_id, v_viewer_id, 'viewer', 'active'),
    (v_org_a_id, v_legacy_id, 'member', 'active'),
    (v_org_a_id, v_blocked_owner_id, 'owner', 'active'),
    (v_org_b_id, v_owner_id, 'owner', 'active'),
    (v_org_c_id, v_cross_org_user_id, 'owner', 'active');

  -- Switch to authenticated role
  execute 'set local role authenticated';

  -- A) Owner can create a brand
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner_id::text, 'role', 'authenticated')::text, true);
  insert into public.company_brands (organization_id, name, industry)
  values (v_org_a_id, 'Test Brand A', 'Technology')
  returning id into v_brand_id;

  -- B) Manager can create a brand
  perform set_config('request.jwt.claims', json_build_object('sub', v_manager_id::text, 'role', 'authenticated')::text, true);
  insert into public.company_brands (organization_id, name, industry)
  values (v_org_a_id, 'Test Brand B', 'Finance')
  returning id into v_brand_id;

  -- C) Editor CANNOT create a brand (insufficient_privilege)
  perform set_config('request.jwt.claims', json_build_object('sub', v_editor_id::text, 'role', 'authenticated')::text, true);
  begin
    insert into public.company_brands (organization_id, name, industry)
    values (v_org_a_id, 'Test Brand C', 'Healthcare');
    raise exception 'Expected insufficient_privilege when editor attempts insert';
  exception when insufficient_privilege then
    null;
  end;

  -- D) Viewer CANNOT create a brand
  perform set_config('request.jwt.claims', json_build_object('sub', v_viewer_id::text, 'role', 'authenticated')::text, true);
  begin
    insert into public.company_brands (organization_id, name, industry)
    values (v_org_a_id, 'Test Brand D', 'Retail');
    raise exception 'Expected insufficient_privilege when viewer attempts insert';
  exception when insufficient_privilege then
    null;
  end;

  -- E) Legacy member CANNOT create a brand
  perform set_config('request.jwt.claims', json_build_object('sub', v_legacy_id::text, 'role', 'authenticated')::text, true);
  begin
    insert into public.company_brands (organization_id, name, industry)
    values (v_org_a_id, 'Test Brand E', 'Education');
    raise exception 'Expected insufficient_privilege when legacy member attempts insert';
  exception when insufficient_privilege then
    null;
  end;

  -- F) Owner can update their brand
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner_id::text, 'role', 'authenticated')::text, true);
  update public.company_brands
  set industry = 'Updated Industry', description = 'Updated description'
  where id = v_brand_id;
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then
    raise exception 'Expected 1 row updated by owner, got %', v_rows;
  end if;

  -- G) Manager can update a brand
  perform set_config('request.jwt.claims', json_build_object('sub', v_manager_id::text, 'role', 'authenticated')::text, true);
  update public.company_brands
  set description = 'Manager updated description'
  where id = v_brand_id;
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then
    raise exception 'Expected 1 row updated by manager, got %', v_rows;
  end if;

  -- Save current industry for null-safe persistence checks
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner_id::text, 'role', 'authenticated')::text, true);
  select industry into v_saved_industry from public.company_brands where id = v_brand_id;
  if v_saved_industry is null then
    raise exception 'Brand row not visible to owner before denial tests';
  end if;

  -- H) Editor CANNOT update a brand - RLS filters to zero rows
  perform set_config('request.jwt.claims', json_build_object('sub', v_editor_id::text, 'role', 'authenticated')::text, true);
  update public.company_brands
  set industry = 'Editor attempt'
  where id = v_brand_id;
  get diagnostics v_rows = row_count;
  if v_rows <> 0 then
    raise exception 'Expected 0 rows updated by editor, got %', v_rows;
  end if;

  -- Verify persisted data unchanged via authorized observer (owner)
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner_id::text, 'role', 'authenticated')::text, true);
  select industry into v_check_industry from public.company_brands where id = v_brand_id;
  if v_check_industry is distinct from v_saved_industry then
    raise exception 'Editor update should not persist; industry changed from % to %', v_saved_industry, v_check_industry;
  end if;

  -- I) Viewer CANNOT update a brand - RLS filters to zero rows
  perform set_config('request.jwt.claims', json_build_object('sub', v_viewer_id::text, 'role', 'authenticated')::text, true);
  update public.company_brands
  set industry = 'Viewer attempt'
  where id = v_brand_id;
  get diagnostics v_rows = row_count;
  if v_rows <> 0 then
    raise exception 'Expected 0 rows updated by viewer, got %', v_rows;
  end if;

  perform set_config('request.jwt.claims', json_build_object('sub', v_owner_id::text, 'role', 'authenticated')::text, true);
  select industry into v_check_industry from public.company_brands where id = v_brand_id;
  if v_check_industry is distinct from v_saved_industry then
    raise exception 'Viewer update should not persist; industry changed from % to %', v_saved_industry, v_check_industry;
  end if;

  -- J) Legacy member CANNOT update a brand - RLS filters to zero rows
  perform set_config('request.jwt.claims', json_build_object('sub', v_legacy_id::text, 'role', 'authenticated')::text, true);
  update public.company_brands
  set industry = 'Legacy attempt'
  where id = v_brand_id;
  get diagnostics v_rows = row_count;
  if v_rows <> 0 then
    raise exception 'Expected 0 rows updated by legacy member, got %', v_rows;
  end if;

  perform set_config('request.jwt.claims', json_build_object('sub', v_owner_id::text, 'role', 'authenticated')::text, true);
  select industry into v_check_industry from public.company_brands where id = v_brand_id;
  if v_check_industry is distinct from v_saved_industry then
    raise exception 'Legacy member update should not persist; industry changed from % to %', v_saved_industry, v_check_industry;
  end if;

  -- K) organisation_id cannot be reassigned - trigger raises 22023
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner_id::text, 'role', 'authenticated')::text, true);
  begin
    update public.company_brands
    set organization_id = v_org_b_id
    where id = v_brand_id;
    raise exception 'Expected check_violation when reassigning organisation_id';
  exception when sqlstate '22023' then
    null;
  end;

  -- L) Owner can delete a brand
  insert into public.company_brands (organization_id, name, industry)
  values (v_org_a_id, 'Brand To Delete', 'Automotive')
  returning id into v_brand_id;
  delete from public.company_brands where id = v_brand_id;
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then
    raise exception 'Expected 1 row deleted by owner, got %', v_rows;
  end if;

  -- M) Manager CANNOT delete a brand - RLS filters to zero rows
  insert into public.company_brands (organization_id, name, industry)
  values (v_org_a_id, 'Brand Manager Delete', 'Food')
  returning id into v_brand_id;
  perform set_config('request.jwt.claims', json_build_object('sub', v_manager_id::text, 'role', 'authenticated')::text, true);
  delete from public.company_brands where id = v_brand_id;
  get diagnostics v_rows = row_count;
  if v_rows <> 0 then
    raise exception 'Expected 0 rows deleted by manager, got %', v_rows;
  end if;
  -- Verify brand still exists via owner
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner_id::text, 'role', 'authenticated')::text, true);
  select count(*) into v_count from public.company_brands where id = v_brand_id;
  if v_count <> 1 then
    raise exception 'Manager delete should not persist; brand count = %', v_count;
  end if;

  -- N) Cross-org user cannot modify Org A brand - genuinely separate membership
  perform set_config('request.jwt.claims', json_build_object('sub', v_cross_org_user_id::text, 'role', 'authenticated')::text, true);
  update public.company_brands
  set industry = 'Cross-org attempt'
  where id = v_brand_id;
  get diagnostics v_rows = row_count;
  if v_rows <> 0 then
    raise exception 'Expected 0 rows updated by cross-org user, got %', v_rows;
  end if;

  -- Verify persisted data unchanged via independent authorized observer (owner)
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner_id::text, 'role', 'authenticated')::text, true);
  select industry into v_check_industry from public.company_brands where id = v_brand_id;
  if v_check_industry is null then
    raise exception 'Brand row not visible to owner after cross-org denial';
  end if;
  if v_check_industry = 'Cross-org attempt' then
    raise exception 'Cross-org update should not persist';
  end if;

  -- O) Blocked owner cannot insert (dedicated pre-created blocked identity with valid org role)
  perform set_config('request.jwt.claims', json_build_object('sub', v_blocked_owner_id::text, 'role', 'authenticated')::text, true);
  begin
    insert into public.company_brands (organization_id, name, industry)
    values (v_org_a_id, 'Blocked Owner Brand', 'Travel');
    raise exception 'Expected insufficient_privilege when blocked owner attempts insert';
  exception when insufficient_privilege then
    null;
  end;

  -- P) Read access preserved for all authenticated active members
  perform set_config('request.jwt.claims', json_build_object('sub', v_editor_id::text, 'role', 'authenticated')::text, true);
  select count(*) into v_count from public.company_brands where organization_id = v_org_a_id;
  if v_count = 0 then
    raise exception 'Expected editor to read company brands';
  end if;

  perform set_config('request.jwt.claims', json_build_object('sub', v_viewer_id::text, 'role', 'authenticated')::text, true);
  select count(*) into v_count from public.company_brands where organization_id = v_org_a_id;
  if v_count = 0 then
    raise exception 'Expected viewer to read company brands';
  end if;

  perform set_config('request.jwt.claims', json_build_object('sub', v_legacy_id::text, 'role', 'authenticated')::text, true);
  select count(*) into v_count from public.company_brands where organization_id = v_org_a_id;
  if v_count = 0 then
    raise exception 'Expected legacy member to read company brands';
  end if;

  execute 'reset role';
end $$;

rollback;
