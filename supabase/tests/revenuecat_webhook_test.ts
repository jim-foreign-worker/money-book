// RevenueCat 웹훅 계산 부분 테스트. 사용: node --test supabase/tests/revenuecat_webhook_test.ts
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { itemsFromSubscriber, same, userIds } from '../functions/revenuecat-webhook/logic.ts';

const U1 = '11111111-2222-3333-4444-555555555555';
const U2 = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee';

test('같은 문자열만 같다', () => {
  assert.equal(same('Bearer abc', 'Bearer abc'), true);
  assert.equal(same('Bearer abc', 'Bearer abd'), false);
  assert.equal(same('', 'x'), false);
  assert.equal(same('abc', 'abcd'), false);
});

test('UUID 사용자만, 겹치지 않게, 소문자로', () => {
  assert.deepEqual(userIds({ app_user_id: U1, original_app_user_id: U1.toUpperCase(), aliases: ['$RCAnonymousID:abc', U1] }), [U1]);
  assert.deepEqual(userIds({ type: 'TRANSFER', transferred_from: [U1], transferred_to: [U2] }), [U1, U2]);
  assert.deepEqual(userIds({ app_user_id: '$RCAnonymousID:abc' }), []);
  assert.deepEqual(userIds(undefined), []);
  assert.deepEqual(userIds({ aliases: 'not-a-list', app_user_id: 42 }), []);
});

test('구독: 스토어와 끝나는 시각, 유예 기간은 늦은 쪽', () => {
  const items = itemsFromSubscriber({
    subscriber: {
      entitlements: {
        premium: { expires_date: '2027-01-10T00:00:00Z', grace_period_expires_date: '2027-01-26T00:00:00Z', product_identifier: 'plus_monthly' },
        gold: { expires_date: null, product_identifier: 'x' },
      },
      subscriptions: { plus_monthly: { store: 'app_store' } },
    },
  });
  assert.deepEqual(items, [{ entitlement: 'premium', expires_at: '2027-01-26T00:00:00Z', store: 'app_store' }]);
});

test('Google: 상품:요금제 키, 평생 구매(non_subscriptions)', () => {
  const items = itemsFromSubscriber({
    subscriber: {
      entitlements: {
        premium: { expires_date: '2027-02-01T00:00:00Z', grace_period_expires_date: null, product_identifier: 'plus', product_plan_identifier: 'monthly' },
        no_ads: { expires_date: null, product_identifier: 'no_ads_forever' },
      },
      subscriptions: { 'plus:monthly': { store: 'play_store' } },
      non_subscriptions: { no_ads_forever: [{ store: 'play_store', purchase_date: '2026-12-01T00:00:00Z' }] },
    },
  });
  assert.deepEqual(items, [
    { entitlement: 'premium', expires_at: '2027-02-01T00:00:00Z', store: 'play_store' },
    { entitlement: 'no_ads', expires_at: null, store: 'play_store' },
  ]);
});

test('권한이 없으면 빈 목록(환불·처음 보는 사람)', () => {
  assert.deepEqual(itemsFromSubscriber({ subscriber: { entitlements: {} } }), []);
  assert.deepEqual(itemsFromSubscriber({}), []);
  assert.deepEqual(itemsFromSubscriber(null), []);
});

test('스토어를 모르면 unknown', () => {
  const items = itemsFromSubscriber({ subscriber: { entitlements: { premium: { expires_date: '2027-01-01T00:00:00Z', product_identifier: 'promo' } } } });
  assert.deepEqual(items, [{ entitlement: 'premium', expires_at: '2027-01-01T00:00:00Z', store: 'unknown' }]);
});
