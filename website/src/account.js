// 홈페이지 계정 페이지: 이메일 코드로 로그인하고 머니북 Plus 쿠폰을 넣는다.
// 서버 호출·로그인 정보는 auth.js(MBAuth). 화면에는 textContent 로만 쓴다(HTML 로 넣지 않는다).
(() => {
  'use strict';

  const main = document.getElementById('account');
  const URL_ = main.dataset.url;
  const KEY = main.dataset.key;
  const LANG = main.dataset.lang;
  const T = JSON.parse(document.getElementById('acc-text').textContent);
  const t = (k, ...args) => args.reduce((s, a) => s.replace('%s', a), T[k] || k);
  const $ = id => document.getElementById(id);

  const show = (id, on) => { $(id).hidden = !on; };
  const msg = text => { $('acc-msg').textContent = text || ''; if (text) $('acc-error').textContent = ''; };
  const err = text => { $('acc-error').textContent = text || ''; if (text) $('acc-msg').textContent = ''; };
  const day = iso => new Intl.DateTimeFormat(LANG, { dateStyle: 'long' }).format(new Date(iso));

  if (!URL_ || !KEY) { show('acc-off', true); return; }
  const api = MBAuth.create(URL_, KEY);
  const { busy } = MBAuth;

  // ───── 화면 ─────
  async function render() {
    const s = await api.session();
    show('acc-login', !s);
    show('acc-me', !!s);
    if (!s) return;
    $('acc-who').textContent = t('signed_in_as', s.email);
    await refreshPlus(s);
  }

  async function refreshPlus(s) {
    $('acc-status').textContent = t('loading');
    const list = $('acc-grants');
    list.replaceChildren();
    try {
      const [grants, stores] = await Promise.all([
        api.call('/rest/v1/premium_grants', { token: s.access, query: { select: 'source,months,starts_at,ends_at', order: 'starts_at.asc' } }),
        api.call('/rest/v1/entitlements', { token: s.access, query: { select: 'expires_at,store', entitlement: 'eq.premium' } }),
      ]);
      const now = Date.now();
      const store = stores.find(x => !x.expires_at || Date.parse(x.expires_at) > now);
      const liveGrants = grants.filter(g => Date.parse(g.ends_at) > now);
      const lastGrant = liveGrants.length ? liveGrants[liveGrants.length - 1].ends_at : null;
      let until = lastGrant;
      if (store && store.expires_at && (!until || Date.parse(store.expires_at) > Date.parse(until))) until = store.expires_at;
      if (store && !store.expires_at) $('acc-status').textContent = t('plus_life');
      else if (until) $('acc-status').textContent = t('plus_until', day(until));
      else $('acc-status').textContent = t('plus_none');
      if (store) list.append(item(t('src_store') + (store.expires_at ? ' · ' + t('until', day(store.expires_at)) : '')));
      for (const g of liveGrants) {
        list.append(item(t(g.source === 'coupon' ? 'src_coupon' : 'src_admin', g.months) + ' · ' + day(g.starts_at) + ' – ' + day(g.ends_at)));
      }
    } catch (e) {
      if (e.status === 401) { api.forget(); return render(); }
      $('acc-status').textContent = e.status === 0 ? t('network') : t('generic');
    }
  }

  function item(text) {
    const li = document.createElement('li');
    li.textContent = text;
    return li;
  }

  // ───── 동작 ─────
  const agree = $('acc-agree');
  agree.addEventListener('change', () => { $('acc-send').disabled = !agree.checked; });

  $('acc-email-form').addEventListener('submit', e => {
    e.preventDefault();
    const email = $('acc-email').value.trim();
    if (!MBAuth.isEmail(email)) { err(t('bad_email')); return; }
    if (!agree.checked) return;
    busy(e.target, async () => {
      try {
        msg(t('sending'));
        await api.sendCode(email, true);
        $('acc-sent-to').textContent = t('sent_to', email);
        show('acc-email-form', false);
        show('acc-code-form', true);
        msg('');
        $('acc-code').focus();
      } catch (ex) { err(t(api.authErrorKey(ex))); }
    });
  });

  $('acc-code-form').addEventListener('submit', e => {
    e.preventDefault();
    const email = $('acc-email').value.trim();
    const token = $('acc-code').value.replace(/\D/g, '');
    if (token.length !== 6) { err(t('bad_code')); return; }
    busy(e.target, async () => {
      try {
        await api.verifyCode(email, token);
        $('acc-code').value = '';
        show('acc-code-form', false);
        show('acc-email-form', true);
        msg('');
        await render();
      } catch (ex) { err(t(api.authErrorKey(ex))); }
    });
  });

  $('acc-back').addEventListener('click', () => {
    show('acc-code-form', false);
    show('acc-email-form', true);
    $('acc-code').value = '';
    msg(''); err('');
  });

  $('acc-signout').addEventListener('click', async () => {
    api.signOut();
    msg(t('signed_out'));
    await render();
  });

  $('acc-coupon-form').addEventListener('submit', e => {
    e.preventDefault();
    const code = $('acc-coupon').value.toUpperCase().replace(/[^A-Z0-9]/g, '');
    if (code.length < 8) { err(t('coupon_bad')); return; }
    busy(e.target, async () => {
      const s = await api.session();
      if (!s) { await render(); return; }
      try {
        const ends = await api.call('/rest/v1/rpc/redeem_coupon', { method: 'POST', token: s.access, body: { coupon_code: code } });
        $('acc-coupon').value = '';
        msg(t('coupon_ok', day(ends)));
        await refreshPlus(s);
      } catch (ex) {
        if (ex.status === 401) { api.forget(); await render(); return; }
        const m = ex.message || '';
        err(ex.status === 0 ? t('network')
          : m.includes('already used') ? t('coupon_used')
          : m.includes('invalid or expired') ? t('coupon_bad')
          : t('generic'));
      }
    });
  });

  api.fromLink().then(ok => { if (!ok) err(t('link_failed')); return render(); });
})();
