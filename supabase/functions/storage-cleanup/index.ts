// 지워진 첨부 사진 파일 정리. storage_trash 에 적힌 경로만 지운다(서버 트리거만 적는다).
// 한 시간마다 pg_cron 이 부른다(20261209000002_photo_cleanup_storage.sql). 누가 불러도 정리를 앞당길 뿐이라 JWT 확인은 끈다.
import { createClient } from 'jsr:@supabase/supabase-js@2';

const BATCH = 500;

Deno.serve(async (req) => {
  if (req.method !== 'POST') return new Response('POST only', { status: 405 });
  const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
    auth: { persistSession: false },
  });
  let removed = 0;
  for (let round = 0; round < 10; round++) {
    const { data, error } = await db.from('storage_trash').select('path').order('deleted_at').limit(BATCH);
    if (error) return Response.json({ removed, error: 'read failed' }, { status: 500 });
    if (!data.length) break;
    const paths = data.map((r) => r.path as string);
    const { error: removeError } = await db.storage.from('attachments').remove(paths);  // 없는 파일은 그냥 넘어간다
    if (removeError) return Response.json({ removed, error: 'remove failed' }, { status: 500 });
    const { error: deleteError } = await db.from('storage_trash').delete().in('path', paths);
    if (deleteError) return Response.json({ removed, error: 'trash update failed' }, { status: 500 });
    removed += paths.length;
    if (paths.length < BATCH) break;
  }
  return Response.json({ removed });
});
