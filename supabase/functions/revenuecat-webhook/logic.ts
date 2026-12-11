// revenuecat-webhook 의 계산 부분(Deno·Node 어디서나 도는 순수 함수). 테스트: node --test supabase/tests/revenuecat_webhook_test.ts

/** 우리가 쓰는 권한. RevenueCat 대시보드의 Entitlement identifier 를 이 이름 그대로 만든다. */
export const MANAGED = ['premium', 'no_ads'] as const;

/** rc_apply 에 넘기는 한 줄. expires_at null = 평생. */
export type Item = { entitlement: string; expires_at: string | null; store: string };

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** 길이가 같을 때 글자마다 끝까지 비교한다(어디서 틀렸는지 시간으로 드러나지 않게). */
export function same(a: string, b: string): boolean {
  const x = new TextEncoder().encode(a);
  const y = new TextEncoder().encode(b);
  let diff = x.length ^ y.length;
  for (let i = 0; i < Math.max(x.length, y.length); i++) diff |= (x[i] ?? 0) ^ (y[i] ?? 0);
  return diff === 0;
}

/**
 * 이벤트에 나오는 앱 사용자 ID 중 우리 계정(Supabase user id = UUID)만, 겹치지 않게.
 * 익명 ID($RCAnonymousID:…)는 버린다. 이전(TRANSFER)은 옮겨 간 쪽과 빠져나간 쪽을 둘 다 다시 맞춘다.
 */
export function userIds(event: unknown): string[] {
  const e = (event ?? {}) as Record<string, unknown>;
  const raw: unknown[] = [
    e.app_user_id,
    e.original_app_user_id,
    ...(Array.isArray(e.aliases) ? e.aliases : []),
    ...(Array.isArray(e.transferred_from) ? e.transferred_from : []),
    ...(Array.isArray(e.transferred_to) ? e.transferred_to : []),
  ];
  const ids = new Set<string>();
  for (const v of raw) if (typeof v === 'string' && UUID.test(v)) ids.add(v.toLowerCase());
  return [...ids].slice(0, 10);
}

const later = (a: string | null | undefined, b: string | null | undefined): string | null => {
  if (!a) return b ?? null;
  if (!b) return a;
  return Date.parse(a) >= Date.parse(b) ? a : b;
};

type Json = Record<string, unknown>;
const obj = (v: unknown): Json => (v && typeof v === 'object' && !Array.isArray(v) ? (v as Json) : {});

/**
 * RevenueCat GET /v1/subscribers/{id} 응답 → rc_apply 에 넘길 목록.
 * - 끝난 권한도 끝난 시각 그대로 넘긴다(서버가 시각으로 판단). 유예 기간(결제 실패 재시도)은 늦은 쪽까지 쳐 준다.
 * - expires_date 가 null 이면 평생(일회성 구매).
 */
export function itemsFromSubscriber(body: unknown): Item[] {
  const sub = obj(obj(body).subscriber);
  const entitlements = obj(sub.entitlements);
  const subscriptions = obj(sub.subscriptions);
  const nonSubs = obj(sub.non_subscriptions);
  const items: Item[] = [];
  for (const name of MANAGED) {
    if (!(name in entitlements)) continue;
    const ent = obj(entitlements[name]);
    const product = String(ent.product_identifier ?? '');
    const plan = String(ent.product_plan_identifier ?? '');
    const s = obj(subscriptions[product] ?? subscriptions[`${product}:${plan}`]);
    const once = Array.isArray(nonSubs[product]) ? obj((nonSubs[product] as unknown[])[0]) : {};
    const store = String(s.store ?? once.store ?? 'unknown') || 'unknown';
    const expires = ent.expires_date == null
      ? null
      : later(String(ent.expires_date), (ent.grace_period_expires_date as string | null) ?? null);
    items.push({ entitlement: name, expires_at: expires, store });
  }
  return items;
}
