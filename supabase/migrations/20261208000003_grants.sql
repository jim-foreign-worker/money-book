-- 접근 권한을 명시한다(프로젝트의 "새 표 자동 권한" 설정과 상관없이 같게 동작하도록).
-- 실제로 누가 어떤 행을 보고 쓰는지는 RLS 가 정한다. 여기서는 문만 연다.

grant usage on schema public to anon, authenticated;

-- 로그인한 사용자: 표 읽기·쓰기(RLS 적용). 로그인 안 한 사용자(anon): 표 접근 없음.
grant select, insert, update, delete on all tables in schema public to authenticated;
revoke all on all tables in schema public from anon;

-- 서버 안에서만 쓰는 함수(트리거·내부 계산)는 앱이 직접 부르지 못하게 한다.
revoke execute on function
  public.account_sync(uuid),
  public.refresh_private_viewers(uuid),
  public.has_entitlement(uuid, text),
  public.handle_new_user(),
  public.add_owner_member(),
  public.members_changed(),
  public.set_sync_columns(),
  public.refresh_sync_for_account(),
  public.check_same_household(),
  public.check_attachment(),
  public.protect_account(),
  public.protect_transaction()
from public, anon, authenticated;

-- RLS 정책이 부르는 판단 함수는 로그인한 사용자만.
revoke execute on function
  public.is_member(uuid), public.member_role(uuid),
  public.can_edit_account(uuid), public.can_see_account(uuid), public.can_see_transaction(uuid)
from public, anon;
grant execute on function
  public.is_member(uuid), public.member_role(uuid),
  public.can_edit_account(uuid), public.can_see_account(uuid), public.can_see_transaction(uuid)
to authenticated;
