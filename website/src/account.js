// 홈페이지 계정 페이지: 이메일 코드로 로그인하고 머니북 Plus 쿠폰을 넣는다.
// 바깥 라이브러리 없이 Supabase Auth·REST 를 fetch 로 부른다. 화면에는 textContent 로만 쓴다(HTML 로 넣지 않는다).
// 로그인 정보는 sessionStorage(이 탭을 닫으면 사라짐)에만 둔다.
(() => {
  'use strict';

  // 언어 메뉴: 바깥을 누르거나 Esc 로 닫기(다른 페이지의 인라인 스크립트와 같은 동작)
  document.addEventListener('click', e => document.querySelectorAll('details.lang[open]').forEach(d => { if (!d.contains(e.target)) d.open = false; }));
  document.addEventListener('keydown', e => { if (e.key === 'Escape') document.querySelectorAll('details.lang[open]').forEach(d => d.open = false); });

  const main = document.getElementById('account');
  const URL_ = main.dataset.url;
  const KEY = main.dataset.key;
  const LANG = main.dataset.lang;
  const T = JSON.parse(document.getElementById('acc-text').textContent);
  const t = (k, ...args) => args.reduce((s, a) => s.replace('%s', a), T[k] || k);
  const $ = id => document.getElementById(id);
  const STORE = 'mb.session';

  const show = (id, on) => { $(id).hidden = !on; };
  const msg = text => { $('acc-msg').textContent = text || ''; if (text) $('acc-error').textContent = ''; };
  const err = text => { $('acc-error').textContent = text || ''; if (text) $('acc-msg').textContent = ''; };
  const day = iso => new Intl.DateTimeFormat(LANG, { dateStyle: 'long' }).format(new Date(iso));

  if (!URL_ || !KEY) { show('acc-off', true); return; }

  // ───── 서버 ─────
  class ApiError extends Error {
    constructor(status, body) { super(body?.message || body?.msg || body?.error_description || String(status)); this.status = status; this.body = body || {}; }
  }

  async function call(path, { method = 'GET', body, token, query } = {}) {
    const headers = { apikey: KEY, 'Content-Type': 'application/json' };
    if (token) headers.Authorization = 'Bearer ' + token;
    let res;
    try {
      res = await fetch(URL_ + path + (query ? '?' + new URLSearchParams(query) : ''), {
        method, headers, body: body === undefined ? undefined : JSON.stringify(body),
        credentials: 'omit', referrerPolicy: 'no-referrer',
      });
    } catch (_) {
      throw new ApiError(0, { message: 'network' });
    }
    const text = await res.text();
    let data = null;
    try { data = text ? JSON.parse(text) : null; } catch (_) { data = { message: text }; }
    if (!res.ok) throw new ApiError(res.status, data);
    return data;
  }

  // ───── 로그인 정보 ─────
  const load = () => { try { return JSON.parse(sessionStorage.getItem(STORE)); } catch (_) { return null; } };
  const save = s => sessionStorage.setItem(STORE, JSON.stringify(s));
  const forget = () => sessionStorage.removeItem(STORE);

  function fromTokens(d, email) {
    const expiresIn = Number(d.expires_in) || 3600;
    return { access: d.access_token, refresh: d.refresh_token, exp: Date.now() + (expiresIn - 60) * 1000, email: d.user?.email || email || '' };
  }

  async function session() {
    const s = load();
    if (!s) return null;
    if (Date.now() < s.exp) return s;
    try {
      const d = await call('/auth/v1/token', { method: 'POST', query: { grant_type: 'refresh_token' }, body: { refresh_token: s.refresh } });
      const next = fromTokens(d, s.email);
      save(next);
      return next;
    } catch (_) {
      forget();
      return null;
    }
  }

  // 메일의 링크로 들어왔다: 주소 뒤(#)의 토큰을 받아 두고 주소에서 지운다.
  async function fromLink() {
    if (!location.hash || location.hash.length < 2) return;
    const h = new URLSearchParams(location.hash.slice(1));
    history.replaceState(null, '', location.pathname + location.search);
    if (h.get('error') || h.get('error_code')) { err(t('link_failed')); return; }
    const access = h.get('access_token');
    if (!access) return;
    try {
      const user = await call('/auth/v1/user', { token: access });
      save(fromTokens({ access_token: access, refresh_token: h.get('refresh_token'), expires_in: h.get('expires_in'), user }));
    } catch (_) {
      err(t('link_failed'));
    }
  }

  function authMessage(e) {
    if (e.status === 0) return t('network');
    if (e.status === 429) return t('rate');
    const code = e.body.error_code || e.body.code;
    if (code === 'otp_expired' || e.status === 403) return t('bad_code');
    if (code === 'email_address_invalid' || code === 'validation_failed') return t('bad_email');
    return t('generic');
  }

  // ───── 화면 ─────
  async function render() {
    const s = await session();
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
        call('/rest/v1/premium_grants', { token: s.access, query: { select: 'source,months,starts_at,ends_at', order: 'starts_at.asc' } }),
        call('/rest/v1/entitlements', { token: s.access, query: { select: 'expires_at,store', entitlement: 'eq.premium' } }),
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
      if (e.status === 401) { forget(); return render(); }
      $('acc-status').textContent = e.status === 0 ? t('network') : t('generic');
    }
  }

  function item(text) {
    const li = document.createElement('li');
    li.textContent = text;
    return li;
  }

  async function busy(form, run) {
    const buttons = form.querySelectorAll('button');
    buttons.forEach(b => { b.dataset.was = b.disabled ? '1' : ''; b.disabled = true; });
    try { await run(); } finally { buttons.forEach(b => { b.disabled = b.dataset.was === '1'; }); }
  }

  // ───── 동작 ─────
  const agree = $('acc-agree');
  agree.addEventListener('change', () => { $('acc-send').disabled = !agree.checked; });

  $('acc-email-form').addEventListener('submit', e => {
    e.preventDefault();
    const email = $('acc-email').value.trim();
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) { err(t('bad_email')); return; }
    if (!agree.checked) return;
    busy(e.target, async () => {
      try {
        msg(t('sending'));
        const back = location.origin + location.pathname;
        await call('/auth/v1/otp', { method: 'POST', query: { redirect_to: back }, body: { email, create_user: true } });
        $('acc-sent-to').textContent = t('sent_to', email);
        show('acc-email-form', false);
        show('acc-code-form', true);
        msg('');
        $('acc-code').focus();
      } catch (ex) { err(authMessage(ex)); }
    });
  });

  $('acc-code-form').addEventListener('submit', e => {
    e.preventDefault();
    const email = $('acc-email').value.trim();
    const token = $('acc-code').value.replace(/\D/g, '');
    if (token.length !== 6) { err(t('bad_code')); return; }
    busy(e.target, async () => {
      try {
        const d = await call('/auth/v1/verify', { method: 'POST', body: { type: 'email', email, token } });
        save(fromTokens(d, email));
        $('acc-code').value = '';
        show('acc-code-form', false);
        show('acc-email-form', true);
        msg('');
        await render();
      } catch (ex) { err(authMessage(ex)); }
    });
  });

  $('acc-back').addEventListener('click', () => {
    show('acc-code-form', false);
    show('acc-email-form', true);
    $('acc-code').value = '';
    msg(''); err('');
  });

  $('acc-signout').addEventListener('click', async () => {
    const s = load();
    forget();
    if (s) call('/auth/v1/logout', { method: 'POST', query: { scope: 'local' }, token: s.access }).catch(() => {});
    msg(t('signed_out'));
    await render();
  });

  $('acc-coupon-form').addEventListener('submit', e => {
    e.preventDefault();
    const code = $('acc-coupon').value.toUpperCase().replace(/[^A-Z0-9]/g, '');
    if (code.length < 8) { err(t('coupon_bad')); return; }
    busy(e.target, async () => {
      const s = await session();
      if (!s) { await render(); return; }
      try {
        const ends = await call('/rest/v1/rpc/redeem_coupon', { method: 'POST', token: s.access, body: { coupon_code: code } });
        $('acc-coupon').value = '';
        msg(t('coupon_ok', day(ends)));
        await refreshPlus(s);
      } catch (ex) {
        if (ex.status === 401) { forget(); await render(); return; }
        const m = ex.message || '';
        err(ex.status === 0 ? t('network')
          : m.includes('already used') ? t('coupon_used')
          : m.includes('invalid or expired') ? t('coupon_bad')
          : t('generic'));
      }
    });
  });

  fromLink().then(render);
})();
