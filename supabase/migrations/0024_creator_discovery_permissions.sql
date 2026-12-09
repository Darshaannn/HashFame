-- 0024_creator_discovery_permissions.sql
-- Fix creator discovery permissions for authenticated users:
-- 1. Explicitly revoke default privileges on creator_directory_commercial from anon/authenticated.
-- 2. Remove anonymous access from creator_directory and restrict authenticated reads to active accounts.
-- 3. Allow active authenticated users to read public.profiles rows of active creators
--    so registered creator discovery (profiles!inner) returns eligible creators without
--    exposing non-creator profiles or private contact details.

revoke all on public.creator_directory_commercial from anon, authenticated;

revoke all on public.creator_directory from anon;
drop policy if exists "creator_directory_read_anon" on public.creator_directory;
create or replace function private.is_active_profile(p_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.profiles p
    where p.id = p_user_id
      and p.account_state = 'active'
  );
$$;

grant execute on function private.is_active_profile(uuid) to authenticated;

drop policy if exists "creator_directory_read_authenticated" on public.creator_directory;
create policy "creator_directory_read_authenticated"
  on public.creator_directory
  for select
  to authenticated
  using (
    private.is_active()
    and (
      linked_creator_user_id is null
      or private.is_active_profile(linked_creator_user_id)
    )
  );

grant select on public.creator_directory to authenticated;

-- 3. Restrict public.profiles to self-read only; expose only public discovery
--    fields via a dedicated SECURITY DEFINER RPC.
drop policy if exists profiles_creator_discovery_read on public.profiles;

create or replace function public.list_discoverable_creator_profiles(p_user_ids uuid[])
returns table (
  id uuid,
  display_name text,
  avatar_path text,
  verification_status public.verification_status
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null or not private.is_active() then
    raise exception 'Active account required for creator discovery' using errcode = '42501';
  end if;

  return query
  select
    p.id,
    p.display_name,
    p.avatar_path,
    p.verification_status
  from public.profiles p
  where p.id = any(coalesce(p_user_ids, '{}'::uuid[]))
    and p.account_state = 'active'
    and exists (
      select 1
      from public.creator_profiles cp
      where cp.user_id = p.id
    );
end;
$$;

revoke all on function public.list_discoverable_creator_profiles(uuid[]) from public, anon;
grant execute on function public.list_discoverable_creator_profiles(uuid[]) to authenticated;

create or replace function public.search_discoverable_creator_ids(p_query text)
returns table (id uuid)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_pattern text := '%' || coalesce(btrim(p_query), '') || '%';
begin
  if auth.uid() is null or not private.is_active() then
    raise exception 'Active account required for creator discovery' using errcode = '42501';
  end if;

  if coalesce(btrim(p_query), '') = '' then
    return;
  end if;

  return query
  select cp.user_id as id
  from public.creator_profiles cp
  join public.profiles p on p.id = cp.user_id
  where p.account_state = 'active'
    and (
      p.display_name ilike v_pattern
      or cp.professional_name ilike v_pattern
    );
end;
$$;

revoke all on function public.search_discoverable_creator_ids(text) from public, anon;
grant execute on function public.search_discoverable_creator_ids(text) to authenticated;

create or replace function public.search_unified_creator_ids(
  p_query text default null,
  p_city text default null,
  p_state text default null,
  p_availability public.availability_status default null,
  p_is_represented boolean default null,
  p_limit int default 20,
  p_offset int default 0
)
returns table (
  source text,
  creator_id text
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_q text := nullif(btrim(coalesce(p_query, '')), '');
  v_pattern text := '%' || coalesce(btrim(p_query), '') || '%';
  v_city text := nullif(btrim(coalesce(p_city, '')), '');
  v_state text := nullif(btrim(coalesce(p_state, '')), '');
  v_limit int := least(greatest(coalesce(p_limit, 20), 1), 50);
  v_offset int := greatest(coalesce(p_offset, 0), 0);
begin
  if auth.uid() is null or not private.is_active() then
    raise exception 'Active account required for creator discovery' using errcode = '42501';
  end if;

  return query
  with unified as (
    select
      'registered'::text as source,
      cp.user_id::text as creator_id
    from public.creator_profiles cp
    join public.profiles p on p.id = cp.user_id
    where p.account_state = 'active'
      and (v_q is null or p.display_name ilike v_pattern or cp.professional_name ilike v_pattern)
      and (v_city is null or cp.city ilike '%' || v_city || '%')
      and (v_state is null or cp.state ilike '%' || v_state || '%')
      and (p_availability is null or cp.availability_status = p_availability)
      and (p_is_represented is null or cp.is_represented = p_is_represented)

    union all

    select
      'directory'::text as source,
      d.directory_id as creator_id
    from public.creator_directory d
    where d.linked_creator_user_id is null
      and (v_q is null or d.display_name ilike v_pattern or d.instagram_handle ilike v_pattern)
      and (v_city is null or d.city ilike '%' || v_city || '%')
      and v_state is null
      and (p_availability is null or p_availability = 'open')
      and (p_is_represented is null or p_is_represented = false)
  )
  select u.source, u.creator_id
  from unified u
  order by u.source desc, u.creator_id asc
  limit v_limit
  offset v_offset;
end;
$$;

revoke all on function public.search_unified_creator_ids(text, text, text, public.availability_status, boolean, int, int) from public, anon;
grant execute on function public.search_unified_creator_ids(text, text, text, public.availability_status, boolean, int, int) to authenticated;

-- 4. Restrict creator_rate_items so inactive rates are only visible to the owning creator or admins.
drop policy if exists creator_rate_read on public.creator_rate_items;
create policy creator_rate_read
  on public.creator_rate_items
  for select
  to authenticated
  using (
    private.is_active()
    and (is_active = true or user_id = (select auth.uid()) or private.is_admin())
  );

-- 4. Enforce active-account eligibility in search_creators_intelligent RPC.
create or replace function public.search_creators_intelligent(
  p_query text default null,
  p_city text default null,
  p_category text default null,
  p_min_followers bigint default null,
  p_max_followers bigint default null,
  p_limit int default 20,
  p_offset int default 0
)
returns table (
  id text,
  display_name text,
  handle text,
  avatar_path text,
  city text,
  categories text[],
  followers_count bigint,
  is_registered boolean,
  relevance_rank real
) language plpgsql security definer set search_path = public as $$
declare
  v_limit int := least(greatest(coalesce(p_limit, 20), 1), 50);
  v_offset int := greatest(coalesce(p_offset, 0), 0);
begin
  if auth.uid() is null or not private.is_active() then
    raise exception 'Active account required for creator search' using errcode = '42501';
  end if;

  return query
  select
    d.directory_id as id,
    d.display_name,
    d.instagram_handle as handle,
    d.image_path as avatar_path,
    d.city,
    d.categories,
    d.followers_count,
    (d.linked_creator_user_id is not null) as is_registered,
    case
      when p_query is not null and d.instagram_handle ilike p_query then 1.0::real
      when p_query is not null and d.display_name ilike p_query then 0.9::real
      when p_query is not null then extensions.similarity(d.display_name, p_query)::real
      else 0.5::real
    end as relevance_rank
  from public.creator_directory d
  where
    (
      d.linked_creator_user_id is null
      or private.is_active_profile(d.linked_creator_user_id)
    )
    and (p_city is null or d.city ilike '%' || p_city || '%')
    and (p_category is null or p_category = any(d.categories))
    and (p_min_followers is null or d.followers_count >= p_min_followers)
    and (p_max_followers is null or d.followers_count <= p_max_followers)
    and (
      p_query is null
      or p_query = ''
      or d.display_name ilike '%' || p_query || '%'
      or d.instagram_handle ilike '%' || p_query || '%'
    )
  order by relevance_rank desc, d.followers_count desc nulls last
  limit v_limit
  offset v_offset;
end;
$$;

revoke all on function public.search_creators_intelligent(text, text, text, bigint, bigint, int, int) from public, anon;
grant execute on function public.search_creators_intelligent(text, text, text, bigint, bigint, int, int) to authenticated;
