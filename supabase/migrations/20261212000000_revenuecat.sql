-- 스토어 구독(RevenueCat) → entitlements.
-- - 웹훅 Edge Function(revenuecat-webhook)이 RevenueCat 에서 그 사람의 권한을 다시 받아 와 rc_apply 로 통째로 맞춘다.
--   이벤트 순서가 뒤바뀌거나 하나가 빠져도 마지막에 받은 상태가 정답이 된다.
-- - 다루는 권한은 premium(머니북 Plus)과 no_ads(광고 제거)뿐이다.
-- - 관리자가 켠 행(store = 'admin')은 건드리지 않는다. 쿠폰·관리자 Plus 는 premium_grants 라 여기와 상관없다.
-- - 끝난 구독도 끝난 시각 그대로 남긴다(has_entitlement 가 시각을 본다). RevenueCat 에서 사라진 권한(환불 등)만 지운다.

-- 웹훅 전용(service_role). items: [{"entitlement": "premium", "expires_at": "2027-01-01T00:00:00Z" | null, "store": "app_store"}]
-- 돌려주는 값: 이 사람이 있으면 true(없으면 아무것도 하지 않고 false: 가입 전 익명 구매 등).
create function public.rc_apply(u uuid, items jsonb) returns boolean
language plpgsql security definer set search_path = public as $$
declare
  managed constant text[] := array['premium', 'no_ads'];
  keep text[];
begin
  if jsonb_typeof(items) is distinct from 'array' then raise exception 'items must be an array'; end if;
  if not exists (select 1 from auth.users where id = u) then return false; end if;
  perform pg_advisory_xact_lock(hashtext('entitlements:' || u::text));  -- 같은 사람 웹훅이 겹쳐 와도 차례대로

  select coalesce(array_agg(distinct i->>'entitlement'), '{}') into keep
    from jsonb_array_elements(items) i where i->>'entitlement' = any (managed);

  delete from entitlements
    where user_id = u and entitlement = any (managed) and store <> 'admin' and not (entitlement = any (keep));

  insert into entitlements (user_id, entitlement, expires_at, store, updated_at)
    select u, i->>'entitlement', (i->>'expires_at')::timestamptz, coalesce(nullif(i->>'store', ''), 'unknown'), now()
    from jsonb_array_elements(items) i
    where i->>'entitlement' = any (managed)
    on conflict (user_id, entitlement) do update
      set expires_at = excluded.expires_at, store = excluded.store, updated_at = now()
      where entitlements.store <> 'admin';
  return true;
end $$;

-- 앱이 부른다: 내 Plus·광고 제거 상태.
--   premium_until: Plus 가 끝나는 시각(평생이면 'infinity', 아니면 null). 스토어 구독과 쿠폰·관리자 지급 중 늦은 쪽.
--   premium_store: 지금 Plus 가 스토어 구독에서 온 것이면 그 스토어(구독 관리 버튼을 어디로 보낼지), 아니면 null.
create function public.my_plus() returns jsonb
language sql stable security definer set search_path = public as $$
  with me as (select auth.uid() as u),
  store_premium as (
    select e.store, coalesce(e.expires_at, 'infinity'::timestamptz) as until
    from entitlements e, me
    where e.user_id = me.u and e.entitlement = 'premium' and (e.expires_at is null or e.expires_at > now())
  ),
  grant_premium as (
    select max(g.ends_at) as until from premium_grants g, me
    where g.user_id = me.u and g.starts_at <= now() and g.ends_at > now()
  )
  select case when (select u from me) is null then null else jsonb_build_object(
    'premium', has_entitlement((select u from me), 'premium'),
    'premium_until', greatest((select max(until) from store_premium), (select until from grant_premium)),
    'premium_store', (select store from store_premium order by until desc limit 1),
    'no_ads', has_entitlement((select u from me), 'no_ads')
  ) end;
$$;

revoke execute on function public.rc_apply(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.rc_apply(uuid, jsonb) to service_role;
revoke execute on function public.my_plus() from public, anon;
grant execute on function public.my_plus() to authenticated;
