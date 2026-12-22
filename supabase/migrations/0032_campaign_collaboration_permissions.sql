-- 0032_campaign_collaboration_permissions.sql
-- Enforce role-specific, active-account, and RPC-only lifecycle permissions
-- for campaign_applications and collaborations.

-- 1. Campaign Applications: revoke direct UPDATE/DELETE; enforce RPC-only transitions
drop policy if exists applications_update on public.campaign_applications;
revoke update, delete on public.campaign_applications from authenticated;

create policy applications_no_update
  on public.campaign_applications
  for update to authenticated
  using (false)
  with check (false);

create or replace function private.guard_campaign_application_identity()
returns trigger
language plpgsql
as $$
begin
  if new.creator_id is distinct from old.creator_id
     or new.campaign_id is distinct from old.campaign_id then
    raise exception 'creator_id and campaign_id are immutable' using errcode = '22023';
  end if;
  return new;
end;
$$;

drop trigger if exists campaign_applications_guard_identity on public.campaign_applications;
create trigger campaign_applications_guard_identity
  before update on public.campaign_applications
  for each row execute function private.guard_campaign_application_identity();

create or replace function private.record_campaign_application_initial_history()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.campaign_application_status_history (
    application_id,
    from_status,
    to_status,
    changed_by,
    reason
  )
  values (
    new.id,
    null,
    new.status,
    coalesce(auth.uid(), new.creator_id),
    'Application submitted by creator'
  );
  return new;
end;
$$;

drop trigger if exists campaign_applications_record_initial_history on public.campaign_applications;
create trigger campaign_applications_record_initial_history
  after insert on public.campaign_applications
  for each row execute function private.record_campaign_application_initial_history();

-- 2. Harden withdraw_campaign_application (active check + accurate from_status)
create or replace function public.withdraw_campaign_application(p_application_id uuid)
returns public.campaign_applications
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_app public.campaign_applications;
  v_actor uuid := auth.uid();
  v_from_status public.campaign_application_status;
begin
  if v_actor is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;

  if not private.is_active() then
    raise exception 'Account is not active' using errcode = '42501';
  end if;

  select * into v_app from public.campaign_applications where id = p_application_id for update;
  if not found then
    raise exception 'Application not found' using errcode = 'P0002';
  end if;

  if v_app.creator_id <> v_actor then
    raise exception 'Unauthorized to withdraw this application' using errcode = '42501';
  end if;

  if v_app.status in ('selected', 'rejected', 'withdrawn') then
    raise exception 'Cannot withdraw application in status: %', v_app.status using errcode = '22023';
  end if;

  v_from_status := v_app.status;

  update public.campaign_applications
  set status = 'withdrawn',
      withdrawn_at = now(),
      updated_at = now()
  where id = p_application_id
  returning * into v_app;

  insert into public.campaign_application_status_history (
    application_id,
    from_status,
    to_status,
    changed_by,
    reason
  )
  values (
    p_application_id,
    v_from_status,
    'withdrawn',
    v_actor,
    'Withdrawn by creator'
  );

  return v_app;
end;
$$;

-- 3. Harden transition_campaign_application_status (active, role-specific, capacity lock, terminal/duplicate guards)
create or replace function public.transition_campaign_application_status(
  p_application_id uuid,
  p_new_status public.campaign_application_status,
  p_reason text default null
)
returns public.campaign_applications
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_app public.campaign_applications;
  v_campaign public.campaigns;
  v_actor uuid := auth.uid();
  v_current_selected_count int;
  v_collab_id uuid;
  v_from_status public.campaign_application_status;
begin
  if v_actor is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;

  if not private.is_active() then
    raise exception 'Account is not active' using errcode = '42501';
  end if;

  select * into v_app from public.campaign_applications where id = p_application_id for update;
  if not found then
    raise exception 'Application not found' using errcode = 'P0002';
  end if;

  select * into v_campaign from public.campaigns where id = v_app.campaign_id for update;
  if not found then
    raise exception 'Campaign not found' using errcode = 'P0002';
  end if;

  if not (private.has_org_role(v_campaign.organization_id, array['owner', 'manager', 'editor']) or private.is_admin()) then
    raise exception 'Unauthorized' using errcode = '42501';
  end if;

  if v_app.creator_id = v_actor and not private.is_admin() then
    raise exception 'Cannot transition your own application' using errcode = '42501';
  end if;

  v_from_status := v_app.status;

  if v_from_status = p_new_status then
    raise exception 'Application is already in status: %', p_new_status using errcode = '22023';
  end if;

  if v_from_status in ('withdrawn', 'rejected', 'selected') then
    raise exception 'Cannot transition application from terminal status: %', v_from_status using errcode = '22023';
  end if;

  if p_new_status = 'withdrawn' then
    raise exception 'Use withdraw_campaign_application to withdraw' using errcode = '22023';
  end if;

  if p_new_status = 'selected' then
    select count(*) into v_current_selected_count
    from public.campaign_applications
    where campaign_id = v_campaign.id and status = 'selected';

    if v_current_selected_count >= v_campaign.creator_slots then
      raise exception 'Campaign creator slot capacity (% slots) reached', v_campaign.creator_slots using errcode = '22023';
    end if;
  end if;

  update public.campaign_applications
  set status = p_new_status,
      reviewed_at = case
        when p_new_status in ('under_review', 'shortlisted', 'selected', 'rejected') and reviewed_at is null
          then now()
        else reviewed_at
      end,
      updated_at = now()
  where id = p_application_id
  returning * into v_app;

  insert into public.campaign_application_status_history (
    application_id,
    from_status,
    to_status,
    changed_by,
    reason
  )
  values (
    p_application_id,
    v_from_status,
    p_new_status,
    v_actor,
    p_reason
  );

  if p_new_status = 'selected' then
    insert into public.collaborations (
      organization_id,
      campaign_id,
      application_id,
      creator_id,
      status,
      compensation_amount,
      currency,
      due_date
    )
    values (
      v_campaign.organization_id,
      v_campaign.id,
      p_application_id,
      v_app.creator_id,
      'active',
      coalesce(v_app.proposed_rate, v_campaign.budget_min),
      v_app.currency,
      v_campaign.content_deadline
    )
    on conflict (application_id) do nothing
    returning id into v_collab_id;

    if v_collab_id is not null then
      insert into public.collaboration_status_history (
        collaboration_id,
        from_status,
        to_status,
        changed_by,
        reason
      )
      values (
        v_collab_id,
        null,
        'active',
        v_actor,
        'Collaboration initiated upon campaign selection'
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
        v_app.creator_id,
        v_collab_id,
        'Application Selected 🎉',
        format('You were selected for "%s"! Tap to open your active collaboration.', v_campaign.title),
        'application_selected',
        format('/collaborations/%s', v_collab_id)
      );
    end if;
  end if;

  return v_app;
end;
$$;

-- 4. Collaborations: revoke direct mutations; enforce RPC-only lifecycle
drop policy if exists collaborations_update on public.collaborations;
revoke insert, update, delete on public.collaborations from authenticated;

create policy collaborations_no_update
  on public.collaborations
  for update to authenticated
  using (false)
  with check (false);

create or replace function private.guard_collaboration_identity()
returns trigger
language plpgsql
as $$
begin
  if new.organization_id is distinct from old.organization_id
     or new.creator_id is distinct from old.creator_id
     or new.campaign_id is distinct from old.campaign_id
     or new.application_id is distinct from old.application_id then
    raise exception 'Collaboration identity columns are immutable' using errcode = '22023';
  end if;
  return new;
end;
$$;

drop trigger if exists collaborations_guard_identity on public.collaborations;
create trigger collaborations_guard_identity
  before update on public.collaborations
  for each row execute function private.guard_collaboration_identity();

-- 5. Harden complete_collaboration (active, role-specific, state & deliverable checks, accurate from_status)
create or replace function public.complete_collaboration(
  p_collaboration_id uuid,
  p_notes text default null
)
returns public.collaborations
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_collab public.collaborations;
  v_actor uuid := auth.uid();
  v_from_status public.collaboration_status;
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

  if not (private.has_org_role(v_collab.organization_id, array['owner', 'manager', 'editor']) or private.is_admin()) then
    raise exception 'Unauthorized to complete collaboration' using errcode = '42501';
  end if;

  if v_collab.status in ('completed', 'cancelled') then
    raise exception 'Cannot complete collaboration in terminal status: %', v_collab.status using errcode = '22023';
  end if;

  if v_collab.status <> 'approved' then
    raise exception 'Collaboration must be in approved status before completion (current: %)', v_collab.status using errcode = '22023';
  end if;

  if exists (
    select 1
    from (
      select distinct on (ds.deliverable_title) ds.status
      from public.deliverable_submissions ds
      where ds.collaboration_id = p_collaboration_id
      order by ds.deliverable_title, ds.version desc
    ) latest
    where latest.status <> 'approved'
  ) then
    raise exception 'Cannot complete collaboration with unapproved current deliverables' using errcode = '22023';
  end if;

  v_from_status := v_collab.status;

  update public.collaborations
  set status = 'completed',
      completed_at = now(),
      updated_at = now()
  where id = p_collaboration_id
  returning * into v_collab;

  insert into public.collaboration_status_history (
    collaboration_id,
    from_status,
    to_status,
    changed_by,
    reason
  )
  values (
    p_collaboration_id,
    v_from_status,
    'completed',
    v_actor,
    coalesce(p_notes, 'Collaboration successfully completed')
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
    'Collaboration Completed 🏆',
    'All deliverables approved and collaboration marked completed. Excellent work!',
    'collaboration_completed',
    format('/collaborations/%s', v_collab.id)
  );

  return v_collab;
end;
$$;

-- 6. Explicit RPC execute grants
grant execute on function public.transition_campaign_application_status(uuid, public.campaign_application_status, text) to authenticated;
grant execute on function public.withdraw_campaign_application(uuid) to authenticated;
grant execute on function public.complete_collaboration(uuid, text) to authenticated;
