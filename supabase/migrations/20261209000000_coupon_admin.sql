-- 쿠폰 관리 화면(홈페이지 /admin/coupons/)용. 관리자 명단에 있는 계정만 부를 수 있다.
-- 관리자 추가는 SQL 편집기에서만:
--   insert into app_admins (user_id) select id from auth.users where email = 'someone@example.com';

create table public.app_admins (
  user_id    uuid primary key references auth.users (id) on delete cascade,
  created_at timestamptz not null default now()
);
alter table public.app_admins enable row level security;  -- 정책 없음: API 로 읽거나 고칠 수 없다
revoke all on public.app_admins from anon, authenticated;

create function public.is_app_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from app_admins where user_id = auth.uid());
$$;

create function public.require_app_admin() returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_app_admin() then raise exception 'admin only'; end if;
end $$;

-- 쿠폰 목록(최근 것부터).
create function public.admin_coupons(max_rows int default 200)
returns table (code text, months int, max_uses int, used_count int, expires_at timestamptz, note text, created_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  perform require_app_admin();
  return query
    select substr(c.code, 1, 4) || '-' || substr(c.code, 5, 4) || '-' || substr(c.code, 9),
           c.months, c.max_uses, c.used_count, c.expires_at, c.note, c.created_at
    from coupons c order by c.created_at desc, c.code limit least(greatest(max_rows, 1), 1000);
end $$;

-- 쿠폰 만들기.
create function public.admin_new_coupons(months int, how_many int default 1, max_uses int default 1,
    valid_days int default 90, note text default '') returns setof text
language plpgsql security definer set search_path = public as $$
begin
  perform require_app_admin();
  return query select * from admin_create_coupons(months, how_many, max_uses, valid_days, note);
end $$;

-- 쿠폰 막기(지금부터 못 씀). 이미 받은 기간은 그대로.
create function public.admin_stop_coupon(coupon_code text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform require_app_admin();
  update coupons set expires_at = now()
    where code = upper(regexp_replace(coalesce(coupon_code, ''), '[^A-Za-z0-9]', '', 'g'))
      and (expires_at is null or expires_at > now());
end $$;

-- 가입한 사람에게 바로 n개월.
create function public.admin_give_premium(email text, months int, note text default '') returns timestamptz
language plpgsql security definer set search_path = public as $$
begin
  perform require_app_admin();
  return admin_grant_premium(email, months, note);
end $$;

-- 최근 지급 내역(쿠폰·직접 지급).
create function public.admin_recent_grants(max_rows int default 100)
returns table (email text, source text, coupon_code text, months int, starts_at timestamptz, ends_at timestamptz, note text, created_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  perform require_app_admin();
  return query
    select u.email::text, g.source, g.coupon_code, g.months, g.starts_at, g.ends_at, g.note, g.created_at
    from premium_grants g join auth.users u on u.id = g.user_id
    order by g.created_at desc limit least(greatest(max_rows, 1), 1000);
end $$;

revoke execute on function public.require_app_admin() from public, anon, authenticated;
revoke execute on function
  public.is_app_admin(),
  public.admin_coupons(int),
  public.admin_new_coupons(int, int, int, int, text),
  public.admin_stop_coupon(text),
  public.admin_give_premium(text, int, text),
  public.admin_recent_grants(int)
from public, anon;
grant execute on function
  public.is_app_admin(),
  public.admin_coupons(int),
  public.admin_new_coupons(int, int, int, int, text),
  public.admin_stop_coupon(text),
  public.admin_give_premium(text, int, text),
  public.admin_recent_grants(int)
to authenticated;
