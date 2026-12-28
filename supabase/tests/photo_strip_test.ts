// 사용: node --test supabase/tests/photo_strip_test.ts
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { withoutMetadata } from '../functions/photo-strip/logic.ts';

const seg = (marker: number, text: string) => {
  const b = Buffer.from(text, 'latin1');
  return [0xff, marker, (b.length + 2) >> 8, (b.length + 2) & 0xff, ...b];
};
const file = (...segments: number[][]) => Uint8Array.from([0xff, 0xd8, ...segments.flat(), 0xff, 0xda, 0, 2, 9, 0xff, 0xe1, 8, 0xff, 0xd9]);
const jfif = seg(0xe0, 'JFIF'), icc = seg(0xe2, 'ICC_PROFILE\0abc'), table = seg(0xdb, 'q');

test('위치·기기 정보와 주석만 빼고 색 프로필과 그림 데이터는 그대로', () => {
  const dirty = file(jfif, seg(0xe1, 'Exif\0\0GPS'), icc, seg(0xe1, 'http://ns.adobe.com/xap/'), seg(0xed, 'Photoshop'), seg(0xe2, 'MPF\0'), table, seg(0xfe, 'memo'));
  assert.deepEqual(withoutMetadata(dirty), file(jfif, icc, table));
});

test('뺄 것이 없으면 같은 객체(다시 쓰지 않는다)', () => {
  const clean = file(jfif, icc, table);
  assert.equal(withoutMetadata(clean), clean);
});

test('JPEG 이 아니거나 잘린 파일은 그대로', () => {
  for (const b of [[], [1, 2, 3, 4, 5], [0xff, 0xd8, 0xff, 0xe1, 0x40, 0, 1]]) {
    const data = Uint8Array.from(b);
    assert.equal(withoutMetadata(data), data);
  }
});
