// RevenueCat 웹훅 → entitlements(머니북 Plus·광고 제거).
//
// - RevenueCat 이 구매·갱신·만료·환불·이전 때마다 부른다. 이벤트 내용을 그대로 믿지 않고,
//   그 사람의 지금 상태를 RevenueCat API 에서 다시 받아 rc_apply 로 통째로 맞춘다(순서가 뒤바뀌거나 빠져도 안전).
// - 앱은 Purchases.logIn(Supabase user id) 로 로그인한 뒤에만 구매하게 한다 → 앱 사용자 ID = auth.users.id.
// - 서버 비밀값(저장소·앱에 없음, supabase secrets set …):
//     REVENUECAT_WEBHOOK_AUTH  RevenueCat 대시보드 웹훅의 Authorization header 값과 똑같이(24자 이상 아무 문자열)
//     REVENUECAT_SECRET_KEY    RevenueCat 프로젝트의 비밀 API 키(sk_…, v1). 앱에 넣는 공개 키가 아니다.
//   둘 중 하나라도 없으면 꺼진 것으로 보고 503 을 돌려준다(RevenueCat 이 나중에 다시 보낸다).
// - RevenueCat 이 부르므로 JWT 확인은 끈다(config.jsonc functions.revenuecat-webhook.verify_jwt). 대신 위 헤더로 확인한다.
// - 실패하면 500 → RevenueCat 이 몇 번 다시 보낸다. 우리와 상관없는 사용자(익명 ID 등)는 200 으로 넘긴다.
import { createClient } from 'jsr:@supabase/supabase-js@2';
import { itemsFromSubscriber, same, userIds } from './logic.ts';

const MIN_AUTH = 24;

Deno.serve(async (req) => {
  if (req.method !== 'POST') return new Response('POST only', { status: 405 });

  const expected = Deno.env.get('REVENUECAT_WEBHOOK_AUTH') ?? '';
  const secretKey = Deno.env.get('REVENUECAT_SECRET_KEY') ?? '';
  if (expected.length < MIN_AUTH || !secretKey) {
    console.log('revenuecat webhook: not configured');
    return Response.json({ error: 'not configured' }, { status: 503 });
  }
  if (!same(req.headers.get('authorization') ?? '', expected)) return Response.json({ error: 'unauthorized' }, { status: 401 });

  let event: unknown;
  try {
    event = (await req.json())?.event;
  } catch {
    return Response.json({ error: 'bad json' }, { status: 400 });
  }
  const type = String((event as Record<string, unknown> | undefined)?.type ?? '');
  const ids = userIds(event);
  if (ids.length === 0) return Response.json({ ok: true, type, users: 0 });

  const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
    auth: { persistSession: false },
  });
  let applied = 0;
  for (const id of ids) {
    const res = await fetch(`https://api.revenuecat.com/v1/subscribers/${encodeURIComponent(id)}`, {
      headers: { Authorization: `Bearer ${secretKey}`, Accept: 'application/json' },
    });
    if (!res.ok) {
      console.log('revenuecat webhook: subscriber fetch failed', res.status);  // 사용자 ID·응답 본문은 남기지 않는다
      return Response.json({ error: 'upstream' }, { status: 500 });
    }
    const items = itemsFromSubscriber(await res.json());
    const { data, error } = await db.rpc('rc_apply', { u: id, items });
    if (error) {
      console.log('revenuecat webhook: rc_apply failed', error.code ?? '');
      return Response.json({ error: 'db' }, { status: 500 });
    }
    if (data === true) applied++;
  }
  console.log('revenuecat webhook:', type, 'applied', applied, 'of', ids.length);
  return Response.json({ ok: true, type, users: applied });
});
