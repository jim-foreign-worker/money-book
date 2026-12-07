-- 머니북 Plus 쿠폰과 관리자 지급.
-- - 쿠폰은 홈페이지(moneybookplus.com/account/)에서만 넣는다. 앱 안에서 자체 쿠폰을 받는 것은 스토어 규칙(3.1.1) 위반.
-- - 쿠폰·관리자 지급 기간은 premium_grants 에 쌓는다. 스토어 구독(entitlements, RevenueCat 웹훅)과는 따로 두고,
--   둘 중 하나라도 살아 있으면 Plus 다(겹치면 늦게 끝나는 쪽까지).
-- - 같은 사람이 쿠폰을 여러 개 넣으면 앞 기간이 끝난 다음에 이어 붙인다.
-- - 쿠폰 만들기·직접 지급은 Supabase 대시보드 SQL 편집기에서만(앱·홈페이지에서는 부를 수 없다):
--     select * from admin_create_coupons(months => 3, how_many => 10, note => '베타 테스터');
--     select admin_grant_premium('someone@example.com', 1, '불편 보상');

create table public.coupons (
  code        text primary key check (code ~ '^[A-Z0-9]{8,20}$'),  -- 하이픈 없이 저장, 보여 줄 때 4자리씩 끊는다
  months      int not null check (months between 1 and 24),
  max_uses    int not null default 1 check (max_uses >= 1),       -- 여러 사람이 쓰는 이벤트 쿠폰이면 크게
  used_count  int not null default 0,
  expires_at  timestamptz,                                         -- 이 시각 이후에는 넣을 수 없다(null = 기한 없음)
  note        text not null default '',
  created_at  timestamptz not null default now()
);

create table public.premium_grants (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null references auth.users (id) on delete cascade,
  source       text not null check (source in ('coupon', 'admin')),
  coupon_code  text references public.coupons (code) on delete set null,
  months       int not null check (months between 1 and 24),
  starts_at    timestamptz not null,
  ends_at      timestamptz not null,
  note         text not null default '',
  created_at   timestamptz not null default now(),
  unique (user_id, coupon_code)  -- 같은 쿠폰을 한 사람이 두 번 쓰지 못한다
);
create index premium_grants_user on public.premium_grants (user_id, ends_at);

alter table public.coupons enable row level security;         -- 정책 없음: API 로는 아무도 못 읽는다
alter table public.premium_grants enable row level security;
create policy premium_grants_select on public.premium_grants for select using (user_id = auth.uid());

revoke all on public.coupons from anon, authenticated;
revoke all on public.premium_grants from anon, authenticated;
grant select on public.premium_grants to authenticated;

-- Plus 판단: 스토어 구독 또는 쿠폰·관리자 지급 기간.
create or replace function public.has_entitlement(u uuid, e text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from entitlements
                 where user_id = u and entitlement = e and (expires_at is null or expires_at > now()))
      or (e = 'premium' and exists (select 1 from premium_grants
                 where user_id = u and starts_at <= now() and ends_at > now()));
$$;

-- 기간을 이어 붙여 준다(내부용). 돌려주는 값: 새 기간이 끝나는 시각.
create function public.grant_premium_months(u uuid, m int, src text, code text, why text) returns timestamptz
language plpgsql security definer set search_path = public as $$
declare
  start_at timestamptz;
  end_at timestamptz;
begin
  perform pg_advisory_xact_lock(hashtext('premium_grants:' || u::text));  -- 동시에 두 개 넣어도 겹치지 않게
  select greatest(now(), coalesce(max(ends_at), now())) into start_at from premium_grants where user_id = u;
  end_at := start_at + make_interval(months => m);
  insert into premium_grants (user_id, source, coupon_code, months, starts_at, ends_at, note)
    values (u, src, code, m, start_at, end_at, coalesce(why, ''));
  return end_at;
end $$;

-- 쿠폰 넣기(홈페이지). 대소문자·하이픈·빈칸은 무시한다.
create function public.redeem_coupon(coupon_code text) returns timestamptz
language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid();
  c coupons;
  clean text := upper(regexp_replace(coalesce(coupon_code, ''), '[^A-Za-z0-9]', '', 'g'));
  end_at timestamptz;
begin
  if me is null then raise exception 'not signed in'; end if;
  select * into c from coupons where code = clean for update;
  if not found or (c.expires_at is not null and c.expires_at < now()) or c.used_count >= c.max_uses then
    raise exception 'coupon is invalid or expired';
  end if;
  if exists (select 1 from premium_grants g where g.user_id = me and g.coupon_code = clean) then
    raise exception 'coupon already used';
  end if;
  end_at := grant_premium_months(me, c.months, 'coupon', clean, '');
  update coupons set used_count = used_count + 1 where code = clean;
  return end_at;
end $$;

-- 쿠폰 만들기(관리자, SQL 편집기). 헷갈리는 글자(0 O 1 I L)는 쓰지 않는다. 12자리 ≈ 60비트.
create function public.admin_create_coupons(months int, how_many int default 1, max_uses int default 1,
    valid_days int default 90, note text default '') returns setof text
language plpgsql security definer set search_path = public as $$
declare
  alphabet constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  b bytea;
  new_code text;
  i int;
  j int;
begin
  if how_many not between 1 and 1000 then raise exception 'how_many must be 1..1000'; end if;
  for i in 1..how_many loop
    loop
      b := extensions.gen_random_bytes(12);
      new_code := '';
      for j in 0..11 loop
        new_code := new_code || substr(alphabet, 1 + (get_byte(b, j) % length(alphabet)), 1);
      end loop;
      exit when not exists (select 1 from coupons c where c.code = new_code);
    end loop;
    insert into coupons (code, months, max_uses, expires_at, note)
      values (new_code, admin_create_coupons.months, admin_create_coupons.max_uses,
              case when valid_days is null then null else now() + make_interval(days => valid_days) end,
              coalesce(admin_create_coupons.note, ''));
    return next substr(new_code, 1, 4) || '-' || substr(new_code, 5, 4) || '-' || substr(new_code, 9, 4);
  end loop;
end $$;

-- 특정 사람에게 바로 n개월 주기(관리자, SQL 편집기).
create function public.admin_grant_premium(email text, months int, note text default '') returns timestamptz
language plpgsql security definer set search_path = public as $$
declare
  u uuid;
begin
  select id into u from auth.users where lower(auth.users.email) = lower(trim(admin_grant_premium.email));
  if u is null then raise exception 'no user with that email (가입한 뒤에만 줄 수 있습니다)'; end if;
  return grant_premium_months(u, months, 'admin', null, note);
end $$;

revoke execute on function
  public.grant_premium_months(uuid, int, text, text, text),
  public.admin_create_coupons(int, int, int, int, text),
  public.admin_grant_premium(text, int, text)
from public, anon, authenticated;
revoke execute on function public.redeem_coupon(text) from public, anon;
grant execute on function public.redeem_coupon(text) to authenticated;
