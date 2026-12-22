-- 0031_deliverable_submission_permissions.sql
-- Enforce RPC-only deliverable submission workflow with authorization checks.
-- Remove direct table mutation privileges; preserve legitimate SELECT.

-- 1. Drop permissive write policies and grants
drop policy if exists deliverable_subs_insert on public.deliverable_submissions;
drop policy if exists deliverable_subs_update on public.deliverable_submissions;
drop policy if exists deliverable_subs_delete on public.deliverable_submissions;

revoke insert, update, delete on public.deliverable_submissions from authenticated;

-- 2. Read: all collaboration participants (existing policy preserved)
-- deliverable_subs_read stays as-is

-- 3. Deny all direct mutations; RPCs use SECURITY DEFINER to bypass RLS
create policy deliverable_subs_no_insert
  on public.deliverable_submissions
  for insert to authenticated
  with check (false);

create policy deliverable_subs_no_update
  on public.deliverable_submissions
  for update to authenticated
  using (false)
  with check (false);

-- 4. Re-grant explicit RPC execution
grant execute on function public.submit_deliverable_content(uuid, text, text, text) to authenticated;
grant execute on function public.review_deliverable_submission(uuid, text, text) to authenticated;

-- 5. Submit Deliverable RPC (SECURITY DEFINER with authorization)
create or replace function public.submit_deliverable_content(
  p_collaboration_id uuid,
  p_deliverable_title text,
  p_content_link text,
  p_creator_notes text default null
)
returns public.deliverable_submissions
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_collab public.collaborations;
  v_actor uuid := auth.uid();
  v_version int := 1;
  v_submission public.deliverable_submissions;
begin
  if v_actor is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;

  if not private.is_active() then
    raise exception 'Account is not active' using errcode = '42501';
  end if;

  select * into v_collab from public.collaborations where id = p_collaboration_id for update;
  if not found then
    raise exception 'Collaboration not found' using errcode = 'P0002';
  end if;

  if v_collab.creator_id <> v_actor then
    raise exception 'Only the assigned creator can submit deliverables' using errcode = '42501';
  end if;

  if v_collab.status in ('completed', 'cancelled') then
    raise exception 'Cannot submit deliverable for completed or cancelled collaboration' using errcode = '22023';
  end if;

  select coalesce(max(version), 0) + 1 into v_version
  from public.deliverable_submissions
  where collaboration_id = p_collaboration_id and deliverable_title = p_deliverable_title;

  insert into public.deliverable_submissions (
    collaboration_id,
    deliverable_title,
    content_link,
    creator_notes,
    status,
    version,
    submitted_at
  )
  values (
    p_collaboration_id,
    p_deliverable_title,
    p_content_link,
    p_creator_notes,
    'submitted',
    v_version,
    now()
  )
  returning * into v_submission;

  update public.collaborations
  set status = 'submitted', updated_at = now()
  where id = p_collaboration_id;

  insert into public.collaboration_status_history (
    collaboration_id,
    from_status,
    to_status,
    changed_by,
    reason
  )
  values (
    p_collaboration_id,
    v_collab.status,
    'submitted',
    v_actor,
    format('Deliverable "%s" v%s submitted', p_deliverable_title, v_version)
  );

  return v_submission;
end;
$$;

-- 6. Review Deliverable RPC (SECURITY DEFINER with comprehensive authorization)
create or replace function public.review_deliverable_submission(
  p_submission_id uuid,
  p_action text,
  p_feedback text default null
)
returns public.deliverable_submissions
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_submission public.deliverable_submissions;
  v_collab public.collaborations;
  v_actor uuid := auth.uid();
  v_new_sub_status public.deliverable_submission_status;
  v_new_collab_status public.collaboration_status;
  v_latest_version int;
begin
  if v_actor is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;

  if not private.is_active() then
    raise exception 'Account is not active' using errcode = '42501';
  end if;

  select * into v_submission from public.deliverable_submissions where id = p_submission_id for update;
  if not found then
    raise exception 'Deliverable submission not found' using errcode = 'P0002';
  end if;

  select * into v_collab from public.collaborations where id = v_submission.collaboration_id for update;
  if not found then
    raise exception 'Collaboration not found' using errcode = 'P0002';
  end if;

  -- Prevent creator self-review (including dual-role users)
  if v_collab.creator_id = v_actor then
    raise exception 'Creators cannot review their own submissions' using errcode = '42501';
  end if;

  -- Enforce org role or admin
  if not (private.has_org_role(v_collab.organization_id, array['owner', 'manager', 'editor']) or private.is_admin()) then
    raise exception 'Unauthorized to review deliverable' using errcode = '42501';
  end if;

  -- No review of completed/cancelled collaborations
  if v_collab.status in ('completed', 'cancelled') then
    raise exception 'Cannot review deliverable for completed or cancelled collaboration' using errcode = '22023';
  end if;

  -- No repeated review (submission must be in 'submitted' status)
  if v_submission.status <> 'submitted' then
    raise exception 'Submission has already been reviewed' using errcode = '22023';
  end if;

  -- No review of superseded versions
  select coalesce(max(version), 0) into v_latest_version
  from public.deliverable_submissions
  where collaboration_id = v_collab.id and deliverable_title = v_submission.deliverable_title;

  if v_submission.version < v_latest_version then
    raise exception 'Cannot review superseded version' using errcode = '22023';
  end if;

  if p_action = 'approve' then
    v_new_sub_status := 'approved';
    v_new_collab_status := 'approved';
  elsif p_action = 'request_revision' then
    v_new_sub_status := 'revision_requested';
    v_new_collab_status := 'revision_requested';
  else
    raise exception 'Invalid review action: %', p_action using errcode = '22023';
  end if;

  update public.deliverable_submissions
  set status = v_new_sub_status,
      feedback = p_feedback,
      reviewed_at = now(),
      reviewed_by = v_actor,
      updated_at = now()
  where id = p_submission_id
  returning * into v_submission;

  update public.collaborations
  set status = v_new_collab_status,
      updated_at = now()
  where id = v_collab.id;

  insert into public.collaboration_status_history (
    collaboration_id,
    from_status,
    to_status,
    changed_by,
    reason
  )
  values (
    v_collab.id,
    v_collab.status,
    v_new_collab_status,
    v_actor,
    coalesce(p_feedback, format('Deliverable marked as %s', v_new_sub_status))
  );

  insert into public.user_activity_feed (
    user_id,
    collaboration_id,
    title,
    subtitle,
    activity_type,
    route
  )
  values (
    v_collab.creator_id,
    v_collab.id,
    case when p_action = 'approve' then 'Deliverable Approved ✨' else 'Revision Requested ✍️' end,
    case when p_action = 'approve' then 'Your submitted deliverable was approved!' else format('Feedback: %s', coalesce(p_feedback, 'Please check revisions.')) end,
    case when p_action = 'approve' then 'deliverable_approved' else 'revision_requested' end,
    format('/collaborations/%s', v_collab.id)
  );

  return v_submission;
end;
$$;

-- 7. Trigger to prevent collaboration_id reassignment on direct UPDATE attempts
create or replace function private.guard_deliverable_submission_collab_id()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.collaboration_id is distinct from old.collaboration_id then
    raise exception 'Cannot modify collaboration_id' using errcode = '22023';
  end if;
  return new;
end;
$$;

drop trigger if exists deliverable_submissions_guard_collab_id
  on public.deliverable_submissions;
create trigger deliverable_submissions_guard_collab_id
  before update on public.deliverable_submissions
  for each row execute function private.guard_deliverable_submission_collab_id();

-- Ensure updated_at trigger remains
drop trigger if exists deliverable_subs_updated
  on public.deliverable_submissions;
create trigger deliverable_subs_updated
  before update on public.deliverable_submissions
  for each row execute function private.touch_updated_at();