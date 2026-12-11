-- 광고 없음 권한(no_ads). 지금은 관리자가 계정별로 켜고 끈다(초기 테스트용).
-- 나중에 '광고 제거' 구독을 붙이면 RevenueCat 웹훅이 같은 entitlements 행(entitlement = 'no_ads', store = 스토어)을 쓴다.
-- 관리자가 끄는 것은 관리자가 켠 행(store = 'admin')뿐이다: 산 구독은 건드리지 않는다.

-- 앱이 부른다: 지금 로그인한 내가 광고 없음인가.
create function public.my_no_ads() returns boolean
language sql stable security definer set search_path = public as $$
  select auth.uid() is not null and has_entitlement(auth.uid(), 'no_ads');
$$;

-- 관리자: 이메일로 광고 없음 켜기/끄기. 돌려주는 값: 바꾼 뒤 그 사람이 광고 없음인지.
create function public.admin_set_no_ads(email text, on_off boolean) returns boolean
language plpgsql security definer set search_path = public as $$
declare
  u uuid;
begin
  perform require_app_admin();
  select id into u from auth.users where lower(auth.users.email) = lower(trim(admin_set_no_ads.email));
  if u is null then raise exception 'no user with that email'; end if;
  if on_off then
    insert into entitlements (user_id, entitlement, expires_at, store)
      values (u, 'no_ads', null, 'admin')
      on conflict (user_id, entitlement) do update
        set expires_at = null, store = 'admin', updated_at = now()
        where entitlements.store = 'admin';  -- 산 구독 행은 그대로 둔다(이미 광고 없음)
  else
    delete from entitlements where user_id = u and entitlement = 'no_ads' and store = 'admin';
  end if;
  return has_entitlement(u, 'no_ads');
end $$;

-- 관리자: 광고 없음인 계정 목록.
create function public.admin_no_ads_list(max_rows int default 300)
returns table (email text, store text, expires_at timestamptz, updated_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  perform require_app_admin();
  return query
    select u.email::text, e.store, e.expires_at, e.updated_at
    from entitlements e join auth.users u on u.id = e.user_id
    where e.entitlement = 'no_ads' and (e.expires_at is null or e.expires_at > now())
    order by e.updated_at desc limit least(greatest(max_rows, 1), 1000);
end $$;

revoke execute on function
  public.my_no_ads(),
  public.admin_set_no_ads(text, boolean),
  public.admin_no_ads_list(int)
from public, anon;
grant execute on function
  public.my_no_ads(),
  public.admin_set_no_ads(text, boolean),
  public.admin_no_ads_list(int)
to authenticated;
