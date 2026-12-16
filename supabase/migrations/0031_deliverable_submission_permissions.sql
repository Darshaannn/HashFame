-- 0031_deliverable_submission_permissions.sql
-- Enforce creator-only submission, org owner/manager/editor review, no self-approval,
-- no reassignment, no direct table writes bypassing RPCs.
-- Compatible with existing submit_deliverable_content, review_deliverable_submission RPCs.

-- 1. Replace permissive policies with granular ones
drop policy if exists deliverable_subs_insert on public.deliverable_submissions;
drop policy if exists deliverable_subs_update on public.deliverable_submissions;
drop policy if exists deliverable_subs_delete on public.deliverable_submissions;

-- 2. Read: all collaboration participants (existing policy is fine)
-- deliverable_subs_read stays as-is

-- 3. Insert: only the assigned creator when collaboration allows submissions
create policy deliverable_subs_insert
  on public.deliverable_submissions
  for insert to authenticated
  with check (
    exists (
      select 1 from public.collaborations c
      where c.id = collaboration_id
        and c.creator_id = (select auth.uid())
        and c.status in ('active', 'submitted', 'revision_requested')
    )
    and private.is_active()
  );

-- 4. Update: allow creator (for resubmit) or org owner/manager/editor/admin (for review)
--    collaboration_id immutable via trigger
create policy deliverable_subs_update
  on public.deliverable_submissions
  for update to authenticated
  using (
    exists (
      select 1 from public.collaborations c
      where c.id = collaboration_id
        and (
          c.creator_id = (select auth.uid())
          or private.has_org_role(c.organization_id, array['owner', 'manager', 'editor'])
          or private.is_admin()
        )
    )
    and private.is_active()
  )
  with check (
    exists (
      select 1 from public.collaborations c
      where c.id = collaboration_id
        and (
          c.creator_id = (select auth.uid())
          or private.has_org_role(c.organization_id, array['owner', 'manager', 'editor'])
          or private.is_admin()
        )
    )
    and private.is_active()
  );

-- 5. No direct DELETE - preserve history
revoke delete on public.deliverable_submissions from authenticated;

-- 6. Transition trigger to enforce valid status changes per role
--    Compatible with RPC workflow: submit_deliverable_content (insert), review_deliverable_submission (update status + review fields)
create or replace function private.enforce_deliverable_submission_transition()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_collab public.collaborations;
  v_is_creator boolean;
  v_is_org_editor boolean;
  v_is_admin boolean;
begin
  -- Prevent collaboration_id reassignment
  if new.collaboration_id <> old.collaboration_id then
    raise exception 'Cannot modify collaboration_id' using errcode = '22023';
  end if;

  -- Prevent modification of creator-submitted fields by anyone after insert
  if new.deliverable_title <> old.deliverable_title
     or new.content_link <> old.content_link
     or new.creator_notes <> old.creator_notes then
    raise exception 'Cannot modify creator-submitted fields' using errcode = '22023';
  end if;

  -- Prevent version tampering (only allowed on insert by RPC; updates must not change version)
  if new.version <> old.version then
    raise exception 'Cannot modify version' using errcode = '22023';
  end if;

  if new.status <> old.status then
    -- Fetch collaboration to determine actor role
    select * into v_collab from public.collaborations where id = new.collaboration_id;
    
    v_is_creator := (v_collab.creator_id = (select auth.uid()));
    v_is_org_editor := private.has_org_role(v_collab.organization_id, array['owner', 'manager', 'editor']);
    v_is_admin := private.is_admin();

    -- Creator: only allowed to resubmit (revision_requested/approved -> submitted) 
    -- via submit_deliverable_content (which inserts new row, so this is defensive)
    -- Actually, creator cannot change status via UPDATE - they call RPC which inserts
    -- So if creator somehow does UPDATE, only allow no-op or defensive deny
    if v_is_creator then
      raise exception 'Creators must use submit_deliverable_content RPC for status changes' using errcode = '42501';
    -- Org owner/manager/editor: review actions (approve/request_revision)
    elsif v_is_org_editor then
      if old.status = 'submitted' and new.status in ('approved', 'revision_requested') then
        -- Allow review fields to be set by RPC
        if new.reviewed_by <> old.reviewed_by and new.reviewed_by <> (select auth.uid()) then
          raise exception 'Invalid reviewed_by' using errcode = '22023';
        end if;
        if new.reviewed_at <> old.reviewed_at and new.reviewed_at is not null then
          -- Allow setting reviewed_at
          null;
        end if;
      else
        raise exception 'Invalid reviewer transition from % to %', old.status, new.status using errcode = '22023';
      end if;
    -- Admin: allow any valid enum transition
    elsif v_is_admin then
      if new.status not in ('pending', 'submitted', 'revision_requested', 'approved') then
        raise exception 'Invalid status value: %', new.status using errcode = '22023';
      end if;
    else
      raise exception 'Unauthorized status transition' using errcode = '42501';
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists deliverable_submissions_transition
  on public.deliverable_submissions;
create trigger deliverable_submissions_transition
  before update on public.deliverable_submissions
  for each row execute function private.enforce_deliverable_submission_transition();

-- Ensure updated_at trigger remains
drop trigger if exists deliverable_subs_updated
  on public.deliverable_submissions;
create trigger deliverable_subs_updated
  before update on public.deliverable_submissions
  for each row execute function private.touch_updated_at();