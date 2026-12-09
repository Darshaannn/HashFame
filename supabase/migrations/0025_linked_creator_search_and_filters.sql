-- 0025_linked_creator_search_and_filters.sql
-- 1. Allow searching registered creators by their linked creator_directory display_name or instagram_handle.
-- 2. Move follower count, price, and platform filtering into search_unified_creator_ids before LIMIT/OFFSET.

drop function if exists public.search_unified_creator_ids(
  text,
  text,
  text,
  public.availability_status,
  boolean,
  int,
  int
);

create or replace function public.search_unified_creator_ids(
  p_query text default null,
  p_city text default null,
  p_state text default null,
  p_availability public.availability_status default null,
  p_is_represented boolean default null,
  p_limit int default 20,
  p_offset int default 0,
  p_min_followers bigint default null,
  p_max_followers bigint default null,
  p_min_price numeric default null,
  p_max_price numeric default null,
  p_platforms text[] default null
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
  v_has_platforms boolean := p_platforms is not null and cardinality(p_platforms) > 0;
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
      and (
        v_q is null
        or p.display_name ilike v_pattern
        or cp.professional_name ilike v_pattern
        or exists (
          select 1
          from public.creator_directory ld
          where ld.linked_creator_user_id = cp.user_id
            and (ld.display_name ilike v_pattern or ld.instagram_handle ilike v_pattern)
        )
      )
      and (v_city is null or cp.city ilike '%' || v_city || '%')
      and (v_state is null or cp.state ilike '%' || v_state || '%')
      and (p_availability is null or cp.availability_status = p_availability)
      and (p_is_represented is null or cp.is_represented = p_is_represented)
      and (
        p_min_followers is null
        or (
          select sum(csa.user_provided_follower_count)
          from public.creator_social_accounts csa
          where csa.user_id = cp.user_id
        ) >= p_min_followers
      )
      and (
        p_max_followers is null
        or (
          select sum(csa.user_provided_follower_count)
          from public.creator_social_accounts csa
          where csa.user_id = cp.user_id
        ) <= p_max_followers
      )
      and (
        p_min_price is null
        or (
          select min(cri.price_amount)
          from public.creator_rate_items cri
          where cri.user_id = cp.user_id
            and cri.is_active = true
        ) >= p_min_price
      )
      and (
        p_max_price is null
        or (
          select min(cri.price_amount)
          from public.creator_rate_items cri
          where cri.user_id = cp.user_id
            and cri.is_active = true
        ) <= p_max_price
      )
      and (
        not v_has_platforms
        or exists (
          select 1
          from public.creator_social_accounts csa
          where csa.user_id = cp.user_id
            and csa.platform::text = any(p_platforms)
        )
      )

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
      and (p_min_followers is null or d.followers_count >= p_min_followers)
      and (p_max_followers is null or d.followers_count <= p_max_followers)
      and p_min_price is null
      and p_max_price is null
      and (not v_has_platforms or 'instagram' = any(p_platforms))
  )
  select u.source, u.creator_id
  from unified u
  order by u.source desc, u.creator_id asc
  limit v_limit
  offset v_offset;
end;
$$;

revoke all on function public.search_unified_creator_ids(text, text, text, public.availability_status, boolean, int, int, bigint, bigint, numeric, numeric, text[]) from public, anon;
grant execute on function public.search_unified_creator_ids(text, text, text, public.availability_status, boolean, int, int, bigint, bigint, numeric, numeric, text[]) to authenticated;
