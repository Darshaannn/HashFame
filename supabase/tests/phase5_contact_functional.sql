-- Functional Database Integration Tests: Phase 03/05 Contact Creator, Quotations & Messaging Trigger
-- supabase/tests/phase5_contact_functional.sql

begin;

create function pg_temp.assert_true(ok boolean, label text) returns void language plpgsql as $$
begin
  if ok is distinct from true then
    raise exception 'FAIL: %', label;
  end if;
  raise notice 'PASS: %', label;
end;
$$;

create function pg_temp.denied(statement text, label text) returns void language plpgsql as $$
begin
  begin
    execute statement;
  exception
    when insufficient_privilege or check_violation or invalid_parameter_value
      or unique_violation or invalid_text_representation or foreign_key_violation
      or raise_exception then
      raise notice 'PASS: %', label;
      return;
  end;
  raise exception 'FAIL: expected rejection: %', label;
end;
$$;

-- Seed synthetic Brand (User A) and Creator (User B)
insert into auth.users(id, email)
values
  ('11111111-1111-4111-8111-111111111111', 'brand_func@test.local'),
  ('22222222-2222-4222-8222-222222222222', 'creator_func@test.local')
on conflict (id) do nothing;

insert into public.creator_profiles(user_id, bio, city, state, country)
values ('22222222-2222-4222-8222-222222222222', 'Test Creator', 'Mumbai', 'Maharashtra', 'IN')
on conflict (user_id) do nothing;

do $$
declare
  v_brand uuid := '11111111-1111-4111-8111-111111111111';
  v_creator uuid := '22222222-2222-4222-8222-222222222222';
  v_req1 uuid;
  v_req2 uuid;
  v_req_decline uuid;
  v_req_cancel uuid;
  v_conv1 uuid;
  v_conv1_repeat uuid;
  v_conv2 uuid;
  v_before_ts timestamptz;
  v_after_ts timestamptz;
  v_top_conv uuid;
begin
  -- 1. Brand sends contact requests
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claim.sub', v_brand::text, true);

  insert into public.creator_contact_requests (
    sender_user_id, sender_organization_name, recipient_creator_id,
    recipient_display_name, is_registered_creator, request_type,
    collaboration_requirement, status
  ) values (
    v_brand, 'Brand Alpha', v_creator, 'Creator Beta', true,
    'request_quotation', 'Need 1 Reel + 2 Stories', 'pending'
  ) returning id into v_req1;

  perform pg_temp.assert_true(v_req1 is not null, '1. Brand creates contact request');

  -- 8. Creator submits quotation BEFORE acceptance (pending)
  perform set_config('request.jwt.claim.sub', v_creator::text, true);

  insert into public.creator_quotations (
    request_id, creator_id, amount, currency, deliverables_summary, timeline_days
  ) values (
    v_req1, v_creator, 15000, 'INR', '1 Reel + 2 Stories', 5
  );
  perform pg_temp.assert_true(
    (select count(*) = 1 from public.creator_quotations where request_id = v_req1 and amount = 15000),
    '8. Creator submits quotation before acceptance (pending)'
  );

  -- 10. Duplicate quotation rejected and original preserved
  perform pg_temp.denied(
    format(
      'insert into public.creator_quotations (request_id, creator_id, amount, currency, deliverables_summary, timeline_days) values (%L, %L, 99999, ''INR'', ''Overwrite'', 1)',
      v_req1, v_creator
    ),
    '10. Duplicate quotation rejected'
  );
  perform pg_temp.assert_true(
    (select amount = 15000 from public.creator_quotations where request_id = v_req1),
    '10. Original quotation amount preserved'
  );

  -- 2. Creator accepts request -> creates conversation
  v_conv1 := public.accept_contact_request(v_req1);
  perform pg_temp.assert_true(v_conv1 is not null, '2. Creator accepts request and conversation created');

  -- 3. Repeated acceptance returns same conversation without duplicates
  v_conv1_repeat := public.accept_contact_request(v_req1);
  perform pg_temp.assert_true(
    v_conv1_repeat = v_conv1 and (select count(*) = 1 from public.outreach_conversations where request_id = v_req1),
    '3. Repeated acceptance does not create duplicate conversation'
  );

  -- Create & accept second request for ordering and post-acceptance quotation test
  perform set_config('request.jwt.claim.sub', v_brand::text, true);
  insert into public.creator_contact_requests (
    sender_user_id, sender_organization_name, recipient_creator_id,
    recipient_display_name, is_registered_creator, request_type,
    collaboration_requirement, status
  ) values (
    v_brand, 'Brand Alpha', v_creator, 'Creator Beta', true,
    'request_quotation', 'Second campaign brief', 'pending'
  ) returning id into v_req2;

  perform set_config('request.jwt.claim.sub', v_creator::text, true);
  v_conv2 := public.accept_contact_request(v_req2);

  -- 9. Quotation AFTER acceptance
  insert into public.creator_quotations (
    request_id, creator_id, amount, currency, deliverables_summary, timeline_days
  ) values (
    v_req2, v_creator, 25000, 'INR', '2 Reels', 7
  );
  perform pg_temp.assert_true(
    (select count(*) = 1 from public.creator_quotations where request_id = v_req2 and amount = 25000),
    '9. Creator submits quotation after acceptance'
  );

  -- 4, 5, 6. Insert message -> migration 0022 trigger updates last_message_at
  select last_message_at into v_before_ts from public.outreach_conversations where id = v_conv1;

  insert into public.outreach_messages (conversation_id, sender_id, sender_name, content, created_at)
  values (v_conv1, v_creator, 'Creator Beta', 'Hello Brand!', now() + interval '5 seconds');

  select last_message_at into v_after_ts from public.outreach_conversations where id = v_conv1;
  perform pg_temp.assert_true(
    v_after_ts > v_before_ts,
    '4/5/6. Migration 0022 trigger updates last_message_at on message insert'
  );

  -- 7. Conversation ordering moves most recently active conversation to top
  select id into v_top_conv
  from public.outreach_conversations
  order by last_message_at desc nulls last
  limit 1;
  perform pg_temp.assert_true(v_top_conv = v_conv1, '7. Conversation ordering moves v_conv1 to top');

  -- 11. Decline & Cancel workflows
  perform set_config('request.jwt.claim.sub', v_brand::text, true);
  insert into public.creator_contact_requests (
    sender_user_id, sender_organization_name, recipient_creator_id,
    recipient_display_name, is_registered_creator, request_type,
    collaboration_requirement, status
  ) values (
    v_brand, 'Brand Alpha', v_creator, 'Creator Beta', true,
    'brand_collaboration', 'Decline test', 'pending'
  ) returning id into v_req_decline;

  insert into public.creator_contact_requests (
    sender_user_id, sender_organization_name, recipient_creator_id,
    recipient_display_name, is_registered_creator, request_type,
    collaboration_requirement, status
  ) values (
    v_brand, 'Brand Alpha', v_creator, 'Creator Beta', true,
    'brand_collaboration', 'Cancel test', 'pending'
  ) returning id into v_req_cancel;

  perform public.cancel_contact_request(v_req_cancel, 'No longer needed');
  perform pg_temp.assert_true(
    (select status = 'cancelled' from public.creator_contact_requests where id = v_req_cancel),
    '11a. Brand cancels pending request'
  );

  perform set_config('request.jwt.claim.sub', v_creator::text, true);
  perform public.decline_contact_request(v_req_decline, 'Schedule full');
  perform pg_temp.assert_true(
    (select status = 'declined' from public.creator_contact_requests where id = v_req_decline),
    '11b. Creator declines pending request'
  );
end $$;

rollback;
