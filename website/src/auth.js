// 계정 페이지·관리 페이지가 함께 쓰는 Supabase 로그인·호출.
// 바깥 라이브러리 없이 fetch 로 부른다. 로그인 정보는 sessionStorage(탭을 닫으면 사라짐)에만 둔다.
(() => {
  'use strict';
  const STORE = 'mb.session';
  // 인증 메일 템플릿 언어(supabase/templates, tool/email_langs.py). website/build.py 의 LANGS 와 같게 둔다.
  const MAIL_LANGS = ['ko', 'en', 'vi', 'zh', 'ja', 'th', 'id', 'ru', 'es', 'pt', 'tr', 'fr'];
  const mailLang = () => MAIL_LANGS.includes(document.documentElement.lang) ? document.documentElement.lang : 'en';

  class ApiError extends Error {
    constructor(status, body) {
      super(body?.message || body?.msg || body?.error_description || String(status));
      this.status = status;
      this.body = body || {};
    }
  }

  function create(url, key) {
    async function call(path, { method = 'GET', body, token, query } = {}) {
      const headers = { apikey: key, 'Content-Type': 'application/json' };
      if (token) headers.Authorization = 'Bearer ' + token;
      let res;
      try {
        res = await fetch(url + path + (query ? '?' + new URLSearchParams(query) : ''), {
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

    const load = () => { try { return JSON.parse(sessionStorage.getItem(STORE)); } catch (_) { return null; } };
    const save = s => sessionStorage.setItem(STORE, JSON.stringify(s));
    const forget = () => sessionStorage.removeItem(STORE);

    function fromTokens(d, email) {
      const expiresIn = Number(d.expires_in) || 3600;
      return { access: d.access_token, refresh: d.refresh_token, exp: Date.now() + (expiresIn - 60) * 1000, email: d.user?.email || email || '' };
    }

    // 지금 로그인(만료됐으면 새로 받는다). 없으면 null.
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

    // 메일의 링크로 들어왔다: 주소 뒤(#)의 토큰을 받아 두고 주소에서 지운다. 실패하면 false.
    async function fromLink() {
      if (!location.hash || location.hash.length < 2) return true;
      const h = new URLSearchParams(location.hash.slice(1));
      history.replaceState(null, '', location.pathname + location.search);
      if (h.get('error') || h.get('error_code')) return false;
      const access = h.get('access_token');
      if (!access) return true;
      try {
        const user = await call('/auth/v1/user', { token: access });
        save(fromTokens({ access_token: access, refresh_token: h.get('refresh_token'), expires_in: h.get('expires_in'), user }));
        return true;
      } catch (_) {
        return false;
      }
    }

    // data.lang: 처음 가입할 때 메일 언어로 적힌다(페이지 언어, 메일 템플릿에 없는 언어면 영어). 이미 있는 계정은 앱이 적어 둔 언어를 쓴다.
    const sendCode = (email, createUser) => call('/auth/v1/otp', {
      method: 'POST', query: { redirect_to: location.origin + location.pathname }, body: { email, create_user: createUser, data: { lang: mailLang() } },
    });

    async function verifyCode(email, token) {
      const d = await call('/auth/v1/verify', { method: 'POST', body: { type: 'email', email, token } });
      save(fromTokens(d, email));
    }

    function signOut() {
      const s = load();
      forget();
      if (s) call('/auth/v1/logout', { method: 'POST', query: { scope: 'local' }, token: s.access }).catch(() => {});
    }

    // 로그인 오류 → 문구 키
    function authErrorKey(e) {
      if (e.status === 0) return 'network';
      if (e.status === 429) return 'rate';
      const code = e.body.error_code || e.body.code;
      if (code === 'otp_expired' || e.status === 403) return 'bad_code';
      if (code === 'email_address_invalid' || code === 'validation_failed') return 'bad_email';
      if (code === 'otp_disabled' || code === 'user_not_found') return 'no_account';
      return 'generic';
    }

    return { call, session, forget, fromLink, sendCode, verifyCode, signOut, authErrorKey };
  }

  // 버튼을 잠그고 일을 한다.
  async function busy(form, run) {
    const buttons = form.querySelectorAll('button');
    buttons.forEach(b => { b.dataset.was = b.disabled ? '1' : ''; b.disabled = true; });
    try { await run(); } finally { buttons.forEach(b => { b.disabled = b.dataset.was === '1'; }); }
  }

  // 언어 메뉴: 바깥을 누르거나 Esc 로 닫기
  document.addEventListener('click', e => document.querySelectorAll('details.lang[open]').forEach(d => { if (!d.contains(e.target)) d.open = false; }));
  document.addEventListener('keydown', e => { if (e.key === 'Escape') document.querySelectorAll('details.lang[open]').forEach(d => d.open = false); });

  window.MBAuth = { create, busy, isEmail: s => /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(s) };
})();
