-- Functional SQL tests for 0024_creator_discovery_permissions.sql
-- Covers: authenticated discovery of registered creators (profiles!inner) and
-- imported creator_directory listings, restricted commercial data, non-creator
-- profile privacy, and anon denial.

begin;

do $$
declare
  v_brand_id uuid := gen_random_uuid();
  v_creator_id uuid := gen_random_uuid();
  v_dir_id text := 'dir_test_0024';
  v_count int;
begin
  insert into auth.users (id, email)
  values
    (v_brand_id, 'brand_0024_test@example.invalid'),
    (v_creator_id, 'creator_0024_test@example.invalid');

  update public.profiles
  set display_name = 'Brand User 0024', account_state = 'active'
  where id = v_brand_id;

  update public.profiles
  set display_name = 'Creator User 0024', account_state = 'active', verification_status = 'unverified'
  where id = v_creator_id;

  insert into public.creator_profiles (user_id, professional_name, city)
  values (v_creator_id, 'Creator Pro 0024', 'Mumbai');

  insert into public.creator_directory (directory_id, display_name, instagram_handle, city)
  values (v_dir_id, 'Directory Creator 0024', 'dir_creator_0024', 'Delhi');

  -- 1. Authenticated non-admin brand user can discover registered creator (with profiles join)
  execute 'set local role authenticated';
  perform set_config('request.jwt.claims', json_build_object('sub', v_brand_id::text, 'role', 'authenticated')::text, true);

  select count(*) into v_count
  from public.creator_profiles cp
  join public.profiles p on p.id = cp.user_id
  where cp.user_id = v_creator_id;
  if v_count <> 1 then
    raise exception 'Expected 1 discoverable registered creator, got %', v_count;
  end if;

  -- 2. Authenticated non-admin brand user can discover imported creator_directory
  select count(*) into v_count
  from public.creator_directory
  where directory_id = v_dir_id;
  if v_count <> 1 then
    raise exception 'Expected 1 discoverable directory creator, got %', v_count;
  end if;

  -- 3. Empty result query returns 0 without error
  select count(*) into v_count
  from public.creator_directory
  where directory_id = 'nonexistent_dir_0024';
  if v_count <> 0 then
    raise exception 'Expected 0 for empty discovery query, got %', v_count;
  end if;

  -- 4. Non-creator profiles remain private to other authenticated users
  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_id::text, 'role', 'authenticated')::text, true);
  select count(*) into v_count
  from public.profiles
  where id = v_brand_id;
  if v_count <> 0 then
    raise exception 'Expected non-creator profile to remain private, got %', v_count;
  end if;

  -- 5. Commercial directory table remains restricted
  begin
    perform 1 from public.creator_directory_commercial limit 1;
    raise exception 'Expected insufficient_privilege on creator_directory_commercial';
  exception when insufficient_privilege then
    null;
  end;

  -- 6. Anonymous role cannot read creator_directory
  execute 'set local role anon';
  begin
    perform 1 from public.creator_directory limit 1;
    raise exception 'Expected insufficient_privilege for anon on creator_directory';
  exception when insufficient_privilege then
    null;
  end;

  execute 'reset role';
end $$;

rollback;
