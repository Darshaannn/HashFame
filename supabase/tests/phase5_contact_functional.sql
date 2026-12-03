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

create function pg_temp.denied_unique(statement text, label text) returns void language plpgsql as $$
begin
  begin
    execute statement;
  exception
    when unique_violation then
      raise notice 'PASS: %', label;
      return;
  end;
  raise exception 'FAIL: expected unique_violation: %', label;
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
  v_top_before uuid;
  v_top_after uuid;
begin
  -- 1. Brand sends contact request 1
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
    request_id, creator_id, proposed_amount, currency, deliverable_description, timeline
  ) values (
    v_req1, v_creator, 15000, 'INR', '1 Reel + 2 Stories', '5 days'
  );
  perform pg_temp.assert_true(
    (select count(*) = 1 from public.creator_quotations where request_id = v_req1 and proposed_amount = 15000),
    '8. Creator submits quotation before acceptance (pending)'
  );

  -- 10. Duplicate quotation rejected by unique constraint and original preserved
  perform pg_temp.denied_unique(
    format(
      'insert into public.creator_quotations (request_id, creator_id, proposed_amount, currency, deliverable_description, timeline) values (%L, %L, 99999, ''INR'', ''Overwrite'', ''1 day'')',
      v_req1, v_creator
    ),
    '10. Duplicate quotation rejected with unique_violation'
  );
  perform pg_temp.assert_true(
    (select proposed_amount = 15000 from public.creator_quotations where request_id = v_req1),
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
    request_id, creator_id, proposed_amount, currency, deliverable_description, timeline
  ) values (
    v_req2, v_creator, 25000, 'INR', '2 Reels', '7 days'
  );
  perform pg_temp.assert_true(
    (select count(*) = 1 from public.creator_quotations where request_id = v_req2 and proposed_amount = 25000),
    '9. Creator submits quotation after acceptance'
  );

  -- 7a. Insert message into v_conv2 -> trigger updates last_message_at and v_conv2 sorts on top
  insert into public.outreach_messages (conversation_id, sender_id, sender_name, content, created_at)
  values (v_conv2, v_creator, 'Creator Beta', 'Message in conv 2', now() + interval '5 seconds');

  select id into v_top_before
  from public.outreach_conversations
  where id in (v_conv1, v_conv2)
  order by last_message_at desc nulls last
  limit 1;
  perform pg_temp.assert_true(v_top_before = v_conv2, '7a. Conversation ordering has v_conv2 on top after message in v_conv2');

  -- 4, 5, 6. Insert later message into v_conv1 -> migration 0022 trigger updates last_message_at
  select last_message_at into v_before_ts from public.outreach_conversations where id = v_conv1;

  insert into public.outreach_messages (conversation_id, sender_id, sender_name, content, created_at)
  values (v_conv1, v_creator, 'Creator Beta', 'Hello Brand!', now() + interval '15 seconds');

  select last_message_at into v_after_ts from public.outreach_conversations where id = v_conv1;
  perform pg_temp.assert_true(
    v_after_ts > v_before_ts,
    '4/5/6. Migration 0022 trigger updates last_message_at on message insert'
  );

  -- 7b. Conversation ordering moves v_conv1 to top after new message
  select id into v_top_after
  from public.outreach_conversations
  where id in (v_conv1, v_conv2)
  order by last_message_at desc nulls last
  limit 1;
  perform pg_temp.assert_true(v_top_after = v_conv1, '7b. Conversation ordering moves v_conv1 to top after message');

  -- 11a. Decline workflow (completed before creating next pending request)
  perform set_config('request.jwt.claim.sub', v_brand::text, true);
  insert into public.creator_contact_requests (
    sender_user_id, sender_organization_name, recipient_creator_id,
    recipient_display_name, is_registered_creator, request_type,
    collaboration_requirement, status
  ) values (
    v_brand, 'Brand Alpha', v_creator, 'Creator Beta', true,
    'brand_collaboration', 'Decline test', 'pending'
  ) returning id into v_req_decline;

  perform set_config('request.jwt.claim.sub', v_creator::text, true);
  perform public.decline_contact_request(v_req_decline, 'Schedule full');
  perform pg_temp.assert_true(
    (select status = 'declined' from public.creator_contact_requests where id = v_req_decline),
    '11a. Creator declines pending request'
  );

  -- 11b. Cancel workflow
  perform set_config('request.jwt.claim.sub', v_brand::text, true);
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
    '11b. Brand cancels pending request'
  );
end $$;

rollback;
