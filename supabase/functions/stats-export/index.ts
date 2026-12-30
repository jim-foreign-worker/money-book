// 사용 통계의 날짜별 합계를 운영 대시보드(studio417-cs)에 넘긴다. 규격은 그쪽 docs/APP_CONTRACT.md 3절.
// - 합계는 DB 의 stats_export 가 만든다. 기기 id·이벤트 원본·계정·가계부 내용은 나가지 않는다.
// - 열쇠 STATS_EXPORT_KEY(32자 이상)는 서버 비밀값으로만 둔다. 없거나 짧으면 꺼진 것으로 본다.
// - 로그인한 사람이 아니라 대시보드가 부르므로 JWT 확인은 끄고 열쇠를 여기서 확인한다(config.jsonc).
import { createClient } from 'jsr:@supabase/supabase-js@2';
import { range, refuse } from './logic.ts';

Deno.serve(async (req) => {
  if (req.method !== 'POST') return new Response('POST only', { status: 405 });
  const refused = refuse(req.headers.get('authorization'), Deno.env.get('STATS_EXPORT_KEY'));
  if (refused) return Response.json({ error: refused === 503 ? 'not configured' : 'unauthorized' }, { status: refused });
  const days = range(await req.json().catch(() => null));
  if (!days) return Response.json({ error: 'invalid range' }, { status: 400 });

  const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
    auth: { persistSession: false },
  });
  const { data, error } = await db.rpc('stats_export', { from_day: days.from, to_day: days.to });
  if (error) {
    console.log('stats export failed', error.code ?? '');
    return Response.json({ error: 'read failed' }, { status: 500 });
  }
  return Response.json({ v: 1, app: 'moneybook', rows: data }, { headers: { 'Cache-Control': 'no-store' } });
});
