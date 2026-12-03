-- Forward-only migration 0022: Fix touch_outreach_conversation_last_message_at()
-- 0022_phase5_fix_conversation_timestamp_trigger.sql
-- Removes reference to nonexistent outreach_conversations.updated_at column.

create or replace function private.touch_outreach_conversation_last_message_at()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.outreach_conversations
  set last_message_at = greatest(coalesce(last_message_at, new.created_at), new.created_at)
  where id = new.conversation_id;
  return new;
end;
$$;
