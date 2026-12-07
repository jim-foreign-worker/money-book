-- 이미 내가 쓴 쿠폰을 다시 넣으면 "이미 쓴 쿠폰"으로 알려 준다.
-- (전에는 1회용 쿠폰의 남은 횟수 0 을 먼저 보고 "맞지 않거나 기간이 지남"으로 답했다)
create or replace function public.redeem_coupon(coupon_code text) returns timestamptz
language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid();
  c coupons;
  clean text := upper(regexp_replace(coalesce(coupon_code, ''), '[^A-Za-z0-9]', '', 'g'));
  end_at timestamptz;
begin
  if me is null then raise exception 'not signed in'; end if;
  select * into c from coupons where code = clean for update;
  if found and exists (select 1 from premium_grants g where g.user_id = me and g.coupon_code = clean) then
    raise exception 'coupon already used';
  end if;
  if not found or (c.expires_at is not null and c.expires_at < now()) or c.used_count >= c.max_uses then
    raise exception 'coupon is invalid or expired';
  end if;
  end_at := grant_premium_months(me, c.months, 'coupon', clean, '');
  update coupons set used_count = used_count + 1 where code = clean;
  return end_at;
end $$;
revoke execute on function public.redeem_coupon(text) from public, anon;
grant execute on function public.redeem_coupon(text) to authenticated;
