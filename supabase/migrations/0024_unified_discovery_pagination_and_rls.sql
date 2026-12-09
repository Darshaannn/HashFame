-- 0024_unified_discovery_pagination_and_rls.sql
-- 1. Restricted eligibility helper for linked creators without exposing private profiles.
-- 2. Unified deterministic server-side pagination RPC for registered + imported creators.

create or replace function private.is_eligible_creator(p_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, private
as $$
  select exists (
    select 1
    from public.profiles p
    where p.id = p_user_id
      and p.status = 'active'
  );
$$;

revoke all on function private.is_eligible_creator(uuid) from public;
grant execute on function private.is_eligible_creator(uuid) to authenticated, anon;

-- Update creator_directory_read_authenticated to use private.is_eligible_creator
drop policy if exists "creator_directory_read_authenticated" on public.creator_directory;
create policy "creator_directory_read_authenticated"
  on public.creator_directory
  for select
  to authenticated
  using (
    linked_creator_user_id is null
    or private.is_eligible_creator(linked_creator_user_id)
  );

-- Unified server-side pagination RPC combining registered creator_profiles and
-- imported creator_directory rows with deduplication and deterministic ordering
-- applied BEFORE LIMIT/OFFSET.
create or replace function public.search_unified_creators(
  p_query text default null,
  p_city text default null,
  p_state text default null,
  p_availability text default null,
  p_is_represented boolean default null,
  p_limit int default 20,
  p_offset int default 0
)
returns table (
  creator_id text,
  is_registered boolean,
  display_name text,
  professional_name text,
  avatar_path text,
  city text,
  state text,
  country text,
  primary_category_names text[],
  followers_count bigint,
  availability_status text,
  is_represented boolean,
  linked_creator_user_id uuid
)
language sql
stable
security invoker
set search_path = public, private
as $$
  with registered as (
    select
      cp.user_id::text as creator_id,
      true as is_registered,
      coalesce(nullif(btrim(cp.professional_name), ''), 'Creator') as display_name,
      cp.professional_name,
      null::text as avatar_path,
      cp.city,
      cp.state,
      coalesce(cp.country, 'IN') as country,
      array[]::text[] as primary_category_names,
      null::bigint as followers_count,
      cp.availability_status::text as availability_status,
      cp.is_represented,
      cp.user_id as linked_creator_user_id
    from public.creator_profiles cp
    where private.is_eligible_creator(cp.user_id)
      and (
        p_query is null
        or btrim(p_query) = ''
        or cp.professional_name ilike '%' || btrim(p_query) || '%'
      )
      and (p_city is null or btrim(p_city) = '' or cp.city ilike '%' || btrim(p_city) || '%')
      and (p_state is null or btrim(p_state) = '' or cp.state ilike '%' || btrim(p_state) || '%')
      and (p_availability is null or cp.availability_status::text = p_availability)
      and (p_is_represented is null or cp.is_represented = p_is_represented)
  ),
  imported as (
    select
      cd.directory_id as creator_id,
      false as is_registered,
      cd.display_name,
      case
        when cd.instagram_handle is not null then '@' || cd.instagram_handle
        else null
      end as professional_name,
      cd.image_path as avatar_path,
      cd.city,
      null::text as state,
      'IN'::text as country,
      coalesce(cd.categories, array[]::text[]) as primary_category_names,
      cd.followers_count::bigint as followers_count,
      null::text as availability_status,
      false as is_represented,
      cd.linked_creator_user_id
    from public.creator_directory cd
    where (
        cd.linked_creator_user_id is null
        or private.is_eligible_creator(cd.linked_creator_user_id)
      )
      and not exists (
        select 1
        from registered r
        where r.linked_creator_user_id = cd.linked_creator_user_id
      )
      and (
        p_query is null
        or btrim(p_query) = ''
        or cd.display_name ilike '%' || btrim(p_query) || '%'
        or cd.instagram_handle ilike '%' || btrim(p_query) || '%'
      )
      and (p_city is null or btrim(p_city) = '' or cd.city ilike '%' || btrim(p_city) || '%')
      and (p_state is null or btrim(p_state) = '')
      and p_availability is null
      and (p_is_represented is null or p_is_represented = false)
  ),
  combined as (
    select * from registered
    union all
    select * from imported
  )
  select *
  from combined
  order by is_registered desc, display_name asc, creator_id asc
  limit greatest(p_limit, 1) + 1
  offset greatest(p_offset, 0);
$$;

grant execute on function public.search_unified_creators(text, text, text, text, boolean, int, int)
  to authenticated, anon;
