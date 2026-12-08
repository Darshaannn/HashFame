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
drop policy if exists "creator_directory_read_authenticated" on public.creator_directory;
create policy "creator_directory_read_authenticated"
  on public.creator_directory
  for select
  to authenticated
  using (private.is_active());

grant select on public.creator_directory to authenticated;

drop policy if exists profiles_creator_discovery_read on public.profiles;
create policy profiles_creator_discovery_read
  on public.profiles
  for select
  to authenticated
  using (
    private.is_active()
    and account_state = 'active'
    and exists (
      select 1
      from public.creator_profiles cp
      where cp.user_id = profiles.id
    )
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
    (p_city is null or d.city ilike '%' || p_city || '%')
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
