-- Forward-only migration 0020: Contact Creator RPC & External Outreach Hardening
-- 0020_phase5_contact_outreach_rpc_hardening.sql

-- 1. Secure RPC for updating external outreach stage (only authorized sender or org member)
create or replace function public.update_external_outreach_stage(
  target_request_id uuid,
  p_stage public.external_outreach_stage
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_req record;
begin
  if v_user is null then
    raise exception 'Authentication required';
  end if;

  select id, sender_user_id, sender_organization_id
  into v_req
  from public.creator_contact_requests
  where id = target_request_id
  for update;

  if not found then
    raise exception 'Contact request not found';
  end if;

  if v_req.sender_user_id <> v_user and not (
    v_req.sender_organization_id is not null and exists (
      select 1 from public.organization_memberships om
      where om.organization_id = v_req.sender_organization_id
        and om.user_id = v_user
        and om.membership_status = 'active'
    )
  ) then
    raise exception 'Not authorized to update external outreach stage';
  end if;

  update public.creator_contact_requests
  set external_stage = p_stage,
      updated_at = now()
  where id = target_request_id;
end;
$$;

-- 2. Harden execute privileges on Contact Creator RPCs
revoke all on function public.update_external_outreach_stage(uuid, public.external_outreach_stage) from public, anon;
grant execute on function public.update_external_outreach_stage(uuid, public.external_outreach_stage) to authenticated;

revoke all on function public.accept_contact_request(uuid) from public, anon;
grant execute on function public.accept_contact_request(uuid) to authenticated;

revoke all on function public.decline_contact_request(uuid, text) from public, anon;
grant execute on function public.decline_contact_request(uuid, text) to authenticated;

revoke all on function public.cancel_contact_request(uuid, text) from public, anon;
grant execute on function public.cancel_contact_request(uuid, text) to authenticated;

revoke all on function public.get_creator_contact_options(uuid) from public, anon;
grant execute on function public.get_creator_contact_options(uuid) to authenticated;
