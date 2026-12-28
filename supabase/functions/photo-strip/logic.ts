// photo-strip 의 계산 부분(Deno·Node 어디서나). 테스트: node --test supabase/tests/photo_strip_test.ts

/**
 * JPEG 에서 촬영 위치·시각·기기 정보(EXIF·XMP·IPTC·주석)를 뺀다. 그림 데이터는 건드리지 않아 화질이 그대로다.
 * 앱의 PhotoTools.withoutMetadata(flutter_app/lib/services/photo_tools.dart)와 같은 규칙이다.
 * 뺄 것이 없거나 JPEG 이 아니거나 읽지 못하면 받은 것을 그대로 돌려준다(같은 객체).
 */
export function withoutMetadata(jpeg: Uint8Array): Uint8Array {
  if (jpeg.length < 4 || jpeg[0] !== 0xff || jpeg[1] !== 0xd8) return jpeg;
  const keep: Uint8Array[] = [jpeg.subarray(0, 2)];
  let removed = false;
  let i = 2;
  while (i + 4 <= jpeg.length && jpeg[i] === 0xff) {
    const marker = jpeg[i + 1];
    if (marker === 0xff) { i++; continue; }
    if (marker === 0xda) {
      if (!removed) return jpeg;
      keep.push(jpeg.subarray(i));
      const out = new Uint8Array(keep.reduce((n, k) => n + k.length, 0));
      let at = 0;
      for (const k of keep) { out.set(k, at); at += k.length; }
      return out;
    }
    const end = i + 2 + ((jpeg[i + 2] << 8) | jpeg[i + 3]);
    if (end < i + 4 || end > jpeg.length) return jpeg;
    const icc = marker === 0xe2 && String.fromCharCode(...jpeg.subarray(i + 4, Math.min(end, i + 15))) === 'ICC_PROFILE';
    if (marker === 0xfe || (marker > 0xe0 && marker <= 0xef && marker !== 0xee && !icc)) removed = true;
    else keep.push(jpeg.subarray(i, end));
    i = end;
  }
  return jpeg;
}
