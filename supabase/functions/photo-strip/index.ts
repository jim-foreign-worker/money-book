// 이미 올라간 첨부 사진에서 촬영 위치·기기 정보를 빼는 일회성 작업(2026-12-28). 화질과 경로는 그대로다.
// - 앱 1.0.4 부터는 올리기 전에 뺀다. 이 함수는 그전에 올라간 사진용이고, 끝나면 서버에서 함수와 비밀값을 지운다.
// - 서버 안에서만 읽고 쓴다. 사진 경로·내용은 돌려주지도 기록하지도 않고, 건수만 돌려준다.
// - 비밀값 PHOTO_STRIP_KEY(24자 이상)와 Authorization 이 같을 때만 돈다. 없으면 503.
// - 여러 번 돌려도 된다(뺄 것이 없으면 다시 쓰지 않는다). 본문 {"after": "<지난번 next>", "dry_run": true}
import { createClient } from 'jsr:@supabase/supabase-js@2';
import { same } from '../revenuecat-webhook/logic.ts';
import { withoutMetadata } from './logic.ts';

const BATCH = 20;

Deno.serve(async (req) => {
  if (req.method !== 'POST') return new Response('POST only', { status: 405 });
  const key = Deno.env.get('PHOTO_STRIP_KEY') ?? '';
  if (key.length < 24) return Response.json({ error: 'not configured' }, { status: 503 });
  if (!same(req.headers.get('authorization') ?? '', `Bearer ${key}`)) return Response.json({ error: 'unauthorized' }, { status: 401 });
  const body = await req.json().catch(() => ({}));
  const dryRun = body?.dry_run !== false; // 똑똑히 false 라고 해야 고친다

  const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
    auth: { persistSession: false },
  });
  let query = db.from('attachments').select('id, storage_path, thumb_path').order('id').limit(BATCH);
  if (typeof body?.after === 'string') query = query.gt('id', body.after);
  const { data: rows, error } = await query;
  if (error) return Response.json({ error: 'read failed' }, { status: 500 });

  const files = db.storage.from('attachments');
  const count = { checked: 0, with_metadata: 0, changed: 0, missing: 0, failed: 0 };
  for (const path of rows.flatMap((r) => [r.storage_path, r.thumb_path]).filter(Boolean) as string[]) {
    const { data: blob } = await files.download(path);
    if (!blob) { count.missing++; continue; } // 아직 안 올렸거나 지워진 사진
    count.checked++;
    const before = new Uint8Array(await blob.arrayBuffer());
    const after = withoutMetadata(before);
    if (after === before) continue;
    count.with_metadata++;
    if (dryRun) continue;
    // update 는 있는 파일만 바꾼다: 그 사이 지워진 사진을 되살리지 않는다.
    const { error: failed } = await files.update(path, after, { contentType: 'image/jpeg' });
    if (failed) count.failed++;
    else count.changed++;
  }
  return Response.json({ dry_run: dryRun, ...count, next: rows.length === BATCH ? rows[rows.length - 1].id : null });
});
