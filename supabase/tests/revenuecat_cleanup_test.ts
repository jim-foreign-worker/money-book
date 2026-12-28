// 사용: node --test supabase/tests/revenuecat_cleanup_test.ts
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { deleteCustomer } from '../functions/revenuecat-cleanup/logic.ts';

const ID = '11111111-2222-3333-4444-555555555555';
const answer = (status: number) => (async () => new Response('{}', { status })) as unknown as typeof fetch;

test('그 회원만 DELETE 로 지운다', async () => {
  const calls: [string, RequestInit][] = [];
  const send = (async (url: string, init: RequestInit) => { calls.push([url, init]); return new Response('{}'); }) as unknown as typeof fetch;
  assert.equal(await deleteCustomer(ID, 'key', send), true);
  assert.equal(calls.length, 1);
  assert.equal(calls[0][0], `https://api.revenuecat.com/v1/subscribers/${ID}`);
  assert.equal(calls[0][1].method, 'DELETE');
  assert.equal((calls[0][1].headers as Record<string, string>).Authorization, 'Bearer key');
});

test('이미 없으면 끝난 것으로, 오류·연결 실패는 다음에 다시', async () => {
  assert.equal(await deleteCustomer(ID, 'key', answer(404)), true);
  assert.equal(await deleteCustomer(ID, 'key', answer(500)), false);
  assert.equal(await deleteCustomer(ID, 'key', answer(401)), false);
  assert.equal(await deleteCustomer(ID, 'key', (async () => { throw new Error('offline'); }) as unknown as typeof fetch), false);
});
