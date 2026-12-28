// 탈퇴한 회원의 정보를 RevenueCat 에서도 지운다. rc_delete_queue 에 적힌 번호만 지운다(서버 트리거와 웹훅만 적는다).
// 한 시간마다 pg_cron 이 부른다(20261228000001_revenuecat_deletion_cron.sql). 누가 불러도 삭제를 앞당길 뿐이라 JWT 확인은 끈다.
// REVENUECAT_SECRET_KEY 가 없으면(구독을 켜기 전) 503 이고, 실패한 번호는 남겨 두었다가 다음에 다시 한다.
import { createClient } from 'jsr:@supabase/supabase-js@2';
import { deleteCustomer } from './logic.ts';

Deno.serve(async (req) => {
  if (req.method !== 'POST') return new Response('POST only', { status: 405 });
  const secretKey = Deno.env.get('REVENUECAT_SECRET_KEY') ?? '';
  const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
    auth: { persistSession: false },
  });
  if (!secretKey) {
    // 구독을 켜기 전에는 RevenueCat 에 보낸 정보가 없다. 회원 번호만 쌓이지 않게 30일이 지난 줄을 버린다.
    const old = new Date(Date.now() - 30 * 86400_000).toISOString();
    const { error } = await db.from('rc_delete_queue').delete().lt('queued_at', old);
    if (error) console.log('revenuecat cleanup: purge failed', error.code ?? '');
    return Response.json({ error: 'not configured' }, { status: 503 });
  }
  const { data, error } = await db.from('rc_delete_queue').select('user_id').order('queued_at').limit(100);
  if (error) return Response.json({ error: 'read failed' }, { status: 500 });
  let deleted = 0;
  let failed = 0;
  for (const { user_id } of data) {
    if (!(await deleteCustomer(user_id, secretKey))) { failed++; continue; }
    const { error: left } = await db.from('rc_delete_queue').delete().eq('user_id', user_id);
    if (left) failed++;
    else deleted++;
  }
  if (failed) console.log('revenuecat cleanup: failed', failed); // 회원 번호는 남기지 않는다
  return Response.json({ deleted, failed }, { status: failed ? 500 : 200 });
});
