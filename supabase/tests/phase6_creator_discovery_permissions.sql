-- Functional SQL tests for 0024_creator_discovery_permissions.sql
-- Covers: authenticated discovery of registered creators (profiles!inner) and
-- imported creator_directory listings, restricted commercial data with synthetic
-- records, inactive/blocked account denial, non-creator profile privacy, and anon denial.

begin;

do $$
declare
  v_brand_id uuid := gen_random_uuid();
  v_creator_id uuid := gen_random_uuid();
  v_inactive_id uuid := gen_random_uuid();
  v_dir_id text := 'dir_test_0024';
  v_count int;
begin
  insert into auth.users (id, email)
  values
    (v_brand_id, 'brand_0024_test@example.invalid'),
    (v_creator_id, 'creator_0024_test@example.invalid'),
    (v_inactive_id, 'inactive_0024_test@example.invalid');

  update public.profiles
  set display_name = 'Brand User 0024', account_state = 'active'
  where id = v_brand_id;

  update public.profiles
  set display_name = 'Creator User 0024', account_state = 'active', verification_status = 'unverified'
  where id = v_creator_id;

  update public.profiles
  set display_name = 'Blocked User 0024', account_state = 'blocked'
  where id = v_inactive_id;

  insert into public.creator_profiles (user_id, professional_name, city)
  values (v_creator_id, 'Creator Pro 0024', 'Mumbai');

  insert into public.creator_rate_items (user_id, deliverable_type, price_amount, is_active)
  values
    (v_creator_id, 'instagram_reel', 5000, true),
    (v_creator_id, 'instagram_story', 2500, false);

  insert into public.creator_directory (directory_id, display_name, instagram_handle, city)
  values (v_dir_id, 'Directory Creator 0024', 'dir_creator_0024', 'Delhi');

  insert into public.creator_directory_commercial (directory_id, private_contact)
  values (
    v_dir_id,
    jsonb_build_object('email', 'private_0024@example.invalid', 'phone', '+910000000000')
  );

  -- 1. Authorized service_role can read commercial records
  execute 'set local role service_role';
  select count(*) into v_count
  from public.creator_directory_commercial
  where directory_id = v_dir_id;
  if v_count <> 1 then
    raise exception 'Expected service_role to read 1 commercial record, got %', v_count;
  end if;

  -- 2. Authenticated non-admin brand user can discover registered creator
  --    via creator_profiles + list_discoverable_creator_profiles RPC, while direct
  --    public.profiles read of other users remains denied.
  execute 'set local role authenticated';
  perform set_config('request.jwt.claims', json_build_object('sub', v_brand_id::text, 'role', 'authenticated')::text, true);

  select count(*) into v_count
  from public.creator_profiles cp
  where cp.user_id = v_creator_id;
  if v_count <> 1 then
    raise exception 'Expected 1 discoverable creator_profiles row, got %', v_count;
  end if;

  select count(*) into v_count
  from public.list_discoverable_creator_profiles(array[v_creator_id, v_brand_id]);
  if v_count <> 1 then
    raise exception 'Expected 1 discoverable creator profile from RPC, got %', v_count;
  end if;

  -- Search RPC matches both display_name-only and professional_name queries
  select count(*) into v_count
  from public.search_discoverable_creator_ids('Creator User 0024');
  if v_count <> 1 then
    raise exception 'Expected display_name match in search_discoverable_creator_ids, got %', v_count;
  end if;

  select count(*) into v_count
  from public.search_discoverable_creator_ids('Creator Pro 0024');
  if v_count <> 1 then
    raise exception 'Expected professional_name match in search_discoverable_creator_ids, got %', v_count;
  end if;

  -- Linked creator visibility: active linked creator is visible in creator_directory
  -- without duplicating in search_unified_creator_ids, while blocked linked creator is excluded.
  execute 'reset role';
  insert into public.creator_profiles (user_id, professional_name, city)
  values (v_inactive_id, 'Blocked Creator 0024', 'Mumbai')
  on conflict (user_id) do nothing;

  insert into public.creator_directory (directory_id, display_name, instagram_handle, city, linked_creator_user_id)
  values
    ('dir_linked_active_0024', 'Linked Active 0024', 'linked_active_0024', 'Mumbai', v_creator_id),
    ('dir_linked_blocked_0024', 'Linked Blocked 0024', 'linked_blocked_0024', 'Mumbai', v_inactive_id);

  execute 'set local role authenticated';
  perform set_config('request.jwt.claims', json_build_object('sub', v_brand_id::text, 'role', 'authenticated')::text, true);

  select count(*) into v_count
  from public.creator_directory
  where directory_id = 'dir_linked_active_0024';
  if v_count <> 1 then
    raise exception 'Expected active linked directory row to be visible, got %', v_count;
  end if;

  select count(*) into v_count
  from public.creator_directory
  where directory_id = 'dir_linked_blocked_0024';
  if v_count <> 0 then
    raise exception 'Expected blocked linked directory row to be excluded, got %', v_count;
  end if;

  select count(*) into v_count
  from public.search_unified_creator_ids(p_query := 'Linked Active 0024');
  if v_count <> 1 then
    raise exception 'Expected linked active creator to be returned once by unified search, got %', v_count;
  end if;

  select count(*) into v_count
  from public.search_unified_creator_ids(p_query := 'linked_active_0024');
  if v_count <> 1 then
    raise exception 'Expected linked active creator handle search to return 1, got %', v_count;
  end if;

  select count(*) into v_count
  from public.search_unified_creator_ids(p_query := 'Linked Blocked 0024');
  if v_count <> 0 then
    raise exception 'Expected linked blocked creator to be excluded from unified search, got %', v_count;
  end if;

  -- Verify server-side follower, price, secondary-platform, and pagination filters
  -- using an isolated creator (v_filter_creator_id) so existing rate/privacy assertions remain untouched.
  execute 'reset role';
  declare
    v_filter_creator_id uuid := 'ffffffff-ffff-4fff-8fff-ffffffffffff'::uuid;
    v_pad_id uuid;
    v_i int;
  begin
    insert into auth.users (id, email)
    values (v_filter_creator_id, 'filter_creator_0025@example.invalid')
    on conflict (id) do nothing;

    insert into public.profiles (id, display_name, account_state, onboarding_completed)
    values (v_filter_creator_id, 'Filter Creator 0025', 'active', true)
    on conflict (id) do update set account_state = 'active', onboarding_completed = true;

    insert into public.creator_profiles (user_id, professional_name, city)
    values (v_filter_creator_id, 'Filter Creator 0025', 'Pune')
    on conflict (user_id) do nothing;

    insert into public.creator_social_accounts (user_id, platform, handle, user_provided_follower_count)
    values
      (v_filter_creator_id, 'instagram', 'filter_ig_0025', 50000),
      (v_filter_creator_id, 'youtube', 'filter_yt_0025', 15000)
    on conflict do nothing;

    insert into public.creator_rate_items (user_id, deliverable_type, custom_title, price_amount, currency, is_active)
    values
      (v_filter_creator_id, 'reel'::public.deliverable_type, 'Reel Package', 25000, 'INR', true)
    on conflict do nothing;

    -- Seed 20 deterministic non-matching registered creators that sort before v_filter_creator_id
    for v_i in 1..20 loop
      v_pad_id := ('00000000-0000-4000-8000-' || lpad(v_i::text, 12, '0'))::uuid;
      insert into auth.users (id, email)
      values (v_pad_id, 'pad_0025_' || v_i || '@example.invalid')
      on conflict (id) do nothing;

      insert into public.profiles (id, display_name, account_state, onboarding_completed)
      values (v_pad_id, 'Pad Creator 0025 ' || v_i, 'active', true)
      on conflict (id) do update set account_state = 'active', onboarding_completed = true;

      insert into public.creator_profiles (user_id, professional_name, city)
      values (v_pad_id, 'Pad Creator 0025 ' || v_i, 'Pune')
      on conflict (user_id) do nothing;

      insert into public.creator_social_accounts (user_id, platform, handle, user_provided_follower_count)
      values (v_pad_id, 'instagram', 'pad_ig_0025_' || v_i, 100)
      on conflict do nothing;
    end loop;

    execute 'set local role authenticated';
    perform set_config('request.jwt.claims', json_build_object('sub', v_brand_id::text, 'role', 'authenticated')::text, true);

    -- 1. Unfiltered page 1 (limit 20, offset 0) must NOT contain v_filter_creator_id
    select count(*) into v_count
    from public.search_unified_creator_ids(p_city := 'Pune', p_limit := 20, p_offset := 0)
    where creator_id = v_filter_creator_id::text;
    if v_count <> 0 then
      raise exception 'Expected v_filter_creator_id to be absent from unfiltered page 1, got %', v_count;
    end if;

    -- 2. Unfiltered page 2 (limit 20, offset 20) MUST contain v_filter_creator_id
    select count(*) into v_count
    from public.search_unified_creator_ids(p_city := 'Pune', p_limit := 20, p_offset := 20)
    where creator_id = v_filter_creator_id::text;
    if v_count <> 1 then
      raise exception 'Expected v_filter_creator_id on unfiltered page 2, got %', v_count;
    end if;

    -- 3. Filtered page 1 (followers + price + secondary platform 'youtube') moves v_filter_creator_id onto page 1
    select count(*) into v_count
    from public.search_unified_creator_ids(
      p_city := 'Pune',
      p_min_followers := 60000,
      p_max_followers := 70000,
      p_min_price := 20000,
      p_max_price := 30000,
      p_platforms := array['youtube']::text[],
      p_limit := 20,
      p_offset := 0
    )
    where creator_id = v_filter_creator_id::text;
    if v_count <> 1 then
      raise exception 'Expected v_filter_creator_id on filtered page 1, got %', v_count;
    end if;
  end;

  select count(*) into v_count
  from public.profiles
  where id = v_creator_id;
  if v_count <> 0 then
    raise exception 'Expected direct public.profiles read of another user to be denied, got %', v_count;
  end if;

  -- Pricing privacy: brand sees only active rate items, not inactive ones
  select count(*) into v_count
  from public.creator_rate_items
  where user_id = v_creator_id;
  if v_count <> 1 then
    raise exception 'Expected brand to see only 1 active rate item, got %', v_count;
  end if;

  -- Creator still sees both active and inactive own rate items
  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_id::text, 'role', 'authenticated')::text, true);
  select count(*) into v_count
  from public.creator_rate_items
  where user_id = v_creator_id;
  if v_count <> 2 then
    raise exception 'Expected creator to see both own rate items (2), got %', v_count;
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_brand_id::text, 'role', 'authenticated')::text, true);

  -- 3. Authenticated non-admin brand user can discover imported creator_directory
  select count(*) into v_count
  from public.creator_directory
  where directory_id = v_dir_id;
  if v_count <> 1 then
    raise exception 'Expected 1 discoverable directory creator, got %', v_count;
  end if;

  -- 4. Empty result query returns 0 without error
  select count(*) into v_count
  from public.creator_directory
  where directory_id = 'nonexistent_dir_0024';
  if v_count <> 0 then
    raise exception 'Expected 0 for empty discovery query, got %', v_count;
  end if;

  -- 5. Non-creator profiles remain private to other authenticated users
  perform set_config('request.jwt.claims', json_build_object('sub', v_creator_id::text, 'role', 'authenticated')::text, true);
  select count(*) into v_count
  from public.profiles
  where id = v_brand_id;
  if v_count <> 0 then
    raise exception 'Expected non-creator profile to remain private, got %', v_count;
  end if;

  -- 6. Commercial directory table is denied for authenticated users
  begin
    perform 1 from public.creator_directory_commercial limit 1;
    raise exception 'Expected insufficient_privilege on creator_directory_commercial';
  exception when insufficient_privilege then
    null;
  end;

  -- 7. Blocked accounts cannot read creator_directory or call search_creators_intelligent
  perform set_config('request.jwt.claims', json_build_object('sub', v_inactive_id::text, 'role', 'authenticated')::text, true);
  select count(*) into v_count
  from public.creator_directory
  where directory_id = v_dir_id;
  if v_count <> 0 then
    raise exception 'Expected 0 directory rows for blocked user, got %', v_count;
  end if;

  begin
    perform 1 from public.search_creators_intelligent('Directory', null, null, null, null, 10, 0);
    raise exception 'Expected insufficient_privilege for blocked user on search_creators_intelligent';
  exception when insufficient_privilege then
    null;
  end;

  -- 8. Anonymous role cannot read creator_directory or creator_directory_commercial
  execute 'set local role anon';
  begin
    perform 1 from public.creator_directory limit 1;
    raise exception 'Expected insufficient_privilege for anon on creator_directory';
  exception when insufficient_privilege then
    null;
  end;

  begin
    perform 1 from public.creator_directory_commercial limit 1;
    raise exception 'Expected insufficient_privilege for anon on creator_directory_commercial';
  exception when insufficient_privilege then
    null;
  end;

  execute 'reset role';
end $$;

rollback;
