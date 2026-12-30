// 사용: node --test supabase/tests/stats_export_test.ts
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { range, refuse } from '../functions/stats-export/logic.ts';

const KEY = 'k'.repeat(32);

test('열쇠가 맞을 때만 연다', () => {
  assert.equal(refuse(`Bearer ${KEY}`, KEY), null);
  for (const wrong of [null, '', KEY, 'Bearer ', `Bearer ${KEY}x`, `Bearer ${KEY.slice(1)}`]) assert.equal(refuse(wrong, KEY), 401);
});

test('서버에 열쇠가 없거나 짧으면 맞게 불러도 꺼진 것', () => {
  assert.equal(refuse('Bearer ', undefined), 503);
  assert.equal(refuse('Bearer ', ''), 503);
  assert.equal(refuse('Bearer ' + 'k'.repeat(31), 'k'.repeat(31)), 503);
});

test('기간은 양 끝을 포함해 180일까지', () => {
  assert.deepEqual(range({ from: '2027-01-01', to: '2027-01-31' }), { from: '2027-01-01', to: '2027-01-31' });
  assert.ok(range({ from: '2027-01-01', to: '2027-06-29' }));
  assert.equal(range({ from: '2027-01-01', to: '2027-06-30' }), null);
  for (const bad of [null, {}, [], { from: '2027-01-02', to: '2027-01-01' }, { from: '2027-02-30', to: '2027-03-01' }, { from: 20270101, to: '2027-01-31' }]) {
    assert.equal(range(bad), null);
  }
});
