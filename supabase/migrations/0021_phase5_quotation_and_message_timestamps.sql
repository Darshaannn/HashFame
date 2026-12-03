-- Forward-only migration 0021: Allow quotations on pending/accepted requests & DB-managed conversation timestamps
-- 0021_phase5_quotation_and_message_timestamps.sql

-- 1. Allow creators to submit private quotations on both pending and accepted contact requests
drop policy if exists "quotations_insert" on public.creator_quotations;
create policy "quotations_insert"
  on public.creator_quotations for insert to authenticated
  with check (
    creator_id = auth.uid()
    and exists (
      select 1 from public.creator_contact_requests r
      where r.id = creator_quotations.request_id
        and r.recipient_creator_id = auth.uid()
        and r.status in ('pending', 'accepted')
    )
  );

-- 2. Database-managed atomic timestamp maintenance for outreach_conversations
create or replace function private.touch_outreach_conversation_last_message_at()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.outreach_conversations
  set last_message_at = greatest(coalesce(last_message_at, new.created_at), new.created_at),
      updated_at = now()
  where id = new.conversation_id;
  return new;
end;
$$;

drop trigger if exists trg_outreach_messages_touch_conversation on public.outreach_messages;
create trigger trg_outreach_messages_touch_conversation
  after insert on public.outreach_messages
  for each row
  execute function private.touch_outreach_conversation_last_message_at();
