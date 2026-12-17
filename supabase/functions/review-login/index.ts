// 앱 심사관 로그인. 심사관은 우리 메일로 오는 로그인 코드를 받을 수 없으므로,
// 심사용 계정 하나(REVIEW_EMAIL)만 고정 코드(REVIEW_CODE)로 로그인되게 한다.
//
// - 앱은 평소처럼 메일 코드를 확인하고, 그것이 틀렸을 때만 여기를 부른다(화면은 그대로).
// - 맞으면 로그인 링크용 토큰(hashed_token)을 돌려준다. 메일은 보내지 않는다. 앱이 그 토큰으로 verifyOtp 한다.
// - 값은 서버 비밀값으로만 둔다(저장소·앱에 없음): supabase secrets set REVIEW_EMAIL=… REVIEW_CODE=…
//   둘 중 하나라도 없거나 코드가 12자 미만이면 꺼진 것으로 본다(짧은 코드는 맞힐 수 있다).
// - 심사용 계정은 시험 데이터만 담는다. 심사가 끝나면 비밀값을 지워 끌 수 있다(supabase secrets unset).
// - REVIEW_CODE_UNTIL(ISO 시각, 예: 2026-12-24T00:00:00Z)을 넣으면 그 뒤로는 스스로 꺼진다.
//   심사가 끝난 뒤 코드를 지우는 것을 잊어도 열려 있지 않게, 제출할 때 함께 넣는다. 날짜를 읽을 수 없으면 꺼진 것으로 본다.
// - 로그인 전에 부르므로 JWT 확인은 끈다(config.jsonc functions.review-login.verify_jwt).
import { createClient } from 'jsr:@supabase/supabase-js@2';

const MIN_CODE = 12;

// 길이가 같을 때 글자마다 끝까지 비교한다(어디서 틀렸는지 시간으로 드러나지 않게).
function same(a: string, b: string): boolean {
  const x = new TextEncoder().encode(a);
  const y = new TextEncoder().encode(b);
  let diff = x.length ^ y.length;
  for (let i = 0; i < Math.max(x.length, y.length); i++) diff |= (x[i] ?? 0) ^ (y[i] ?? 0);
  return diff === 0;
}

const no = () => Response.json({ error: 'invalid' }, { status: 400 });

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response(null, { status: 204 });
  if (req.method !== 'POST') return new Response('POST only', { status: 405 });

  const reviewEmail = (Deno.env.get('REVIEW_EMAIL') ?? '').trim().toLowerCase();
  const reviewCode = (Deno.env.get('REVIEW_CODE') ?? '').trim();
  if (!reviewEmail || reviewCode.length < MIN_CODE) return no();
  const until = (Deno.env.get('REVIEW_CODE_UNTIL') ?? '').trim();
  if (until) {
    const end = Date.parse(until);
    if (Number.isNaN(end) || Date.now() >= end) return no();
  }

  let email = '';
  let code = '';
  try {
    const body = await req.json();
    email = String(body?.email ?? '').trim().toLowerCase();
    code = String(body?.code ?? '').trim();
  } catch {
    return no();
  }
  // 이메일이 맞는지 따로 알려 주지 않는다(심사 계정 주소를 떠볼 수 없게).
  if (!(same(email, reviewEmail) && same(code, reviewCode))) return no();

  const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
    auth: { persistSession: false },
  });
  // 심사용 계정이 없으면 이 호출이 만든다(2026-12-10 개발 서버에서 확인). 미리 가입해 두지 않아도 된다.
  const { data, error } = await db.auth.admin.generateLink({ type: 'magiclink', email: reviewEmail });
  const tokenHash = data?.properties?.hashed_token;
  if (error || !tokenHash) {
    console.log('review login: link failed', error?.code ?? error?.status ?? 'no token');
    return Response.json({ error: 'unavailable' }, { status: 500 });
  }
  return Response.json({ token_hash: tokenHash });
});
