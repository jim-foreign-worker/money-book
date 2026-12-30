// 사용 통계·쿠폰·광고 관리(관리자 전용). 권한은 서버(app_admins)가 정하고, 이 화면은 보여 주기만 한다.
// 화면에는 textContent 로만 쓴다(쿠폰 메모·이메일을 HTML 로 넣지 않는다).
(() => {
  'use strict';

  const main = document.getElementById('admin');
  const $ = id => document.getElementById(id);
  const show = (id, on) => { $(id).hidden = !on; };
  const msg = text => { $('adm-msg').textContent = text || ''; if (text) $('adm-error').textContent = ''; };
  const err = text => { $('adm-error').textContent = text || ''; if (text) $('adm-msg').textContent = ''; };
  const day = iso => iso ? new Intl.DateTimeFormat('ko', { dateStyle: 'medium' }).format(new Date(iso)) : '없음';

  if (!main.dataset.url || !main.dataset.key) { show('adm-off', true); return; }
  const api = MBAuth.create(main.dataset.url, main.dataset.key);
  const { busy } = MBAuth;

  const TEXT = {
    network: '인터넷 연결을 확인해 주세요.',
    rate: '잠시 뒤에 다시 시도해 주세요.',
    bad_code: '코드가 맞지 않거나 시간이 지났습니다.',
    bad_email: '이메일 주소를 확인해 주세요.',
    no_account: '가입된 계정이 아닙니다.',
    generic: '처리하지 못했습니다. 잠시 뒤에 다시 시도해 주세요.',
  };

  async function rpc(name, body) {
    const s = await api.session();
    if (!s) { await render(); throw new Error('signed out'); }
    try {
      return await api.call('/rest/v1/rpc/' + name, { method: 'POST', token: s.access, body: body || {} });
    } catch (e) {
      if (e.status === 401) { api.forget(); await render(); }
      throw e;
    }
  }

  function serverError(e) {
    const m = e.message || '';
    if (e.status === 0) return TEXT.network;
    if (e.status === 404) return '서버에 아직 없는 기능입니다. 서버 반영이 필요합니다.';
    if (m.includes('admin only')) return '관리자만 할 수 있습니다.';
    if (m.includes('no user with that email')) return '그 이메일로 가입한 사람이 없습니다. 가입한 뒤에만 줄 수 있습니다.';
    if (m.includes('how_many')) return '장수는 1~100장으로 넣어 주세요.';
    if (m.includes('check constraint') || m.includes('violates')) return '입력한 값을 확인해 주세요(기간 1~24개월).';
    return TEXT.generic;
  }

  // ───── 화면 ─────
  async function render() {
    const s = await api.session();
    show('adm-login', !s);
    show('adm-denied', false);
    show('adm-main', false);
    if (!s) return;
    let admin = false;
    try {
      admin = await api.call('/rest/v1/rpc/is_app_admin', { method: 'POST', token: s.access, body: {} });
    } catch (e) {
      if (e.status === 401) { api.forget(); return render(); }
      err(serverError(e));
      return;
    }
    if (!admin) {
      $('adm-denied-who').textContent = s.email;
      show('adm-denied', true);
      return;
    }
    $('adm-who').textContent = s.email + ' (관리자)';
    show('adm-main', true);
    await Promise.all([loadWeekly(), loadRetention(), loadUse(), loadCoupons(), loadGrants(), loadNoAds()]);
  }

  function cell(tr, text, cls) {
    const td = document.createElement('td');
    td.textContent = text;
    if (cls) td.className = cls;
    tr.append(td);
    return td;
  }

  // ───── 사용 통계 ─────
  const num = n => Number(n).toLocaleString('ko');
  const rate = (n, base) => Number(base) ? Math.round(n / base * 100) + '% (' + num(n) + '/' + num(base) + ')' : '–';
  const week = d => { const [y, m, dd] = d.split('-'); return y + '. ' + Number(m) + '. ' + Number(dd) + '. ~'; };

  // 표 하나를 채운다. 한 표가 실패해도 나머지는 보이게 오류는 그 표 안에 적는다.
  async function fill(id, cols, load, row, empty) {
    const body = $(id);
    const note = text => { const tr = document.createElement('tr'); cell(tr, text, 'dim').colSpan = cols; body.replaceChildren(tr); };
    try {
      const rows = await load();
      if (!rows.length) { note(empty); return; }
      body.replaceChildren(...rows.map(r => { const tr = document.createElement('tr'); row(tr, r); return tr; }));
    } catch (e) { if (e.message !== 'signed out') note(serverError(e)); }
  }

  const loadWeekly = () => fill('adm-weekly', 4, () => rpc('admin_weekly_active', { weeks: 12 }), (tr, r) => {
    cell(tr, week(r.week));
    for (const n of [r.books, r.devices, r.new_devices]) cell(tr, num(n));
  }, '아직 기록이 없습니다.');

  const loadRetention = () => fill('adm-retention', 5, () => rpc('admin_retention', { weeks: 12 }), (tr, r) => {
    cell(tr, week(r.week));
    cell(tr, num(r.devices));
    cell(tr, rate(r.d1, r.d1_base));
    cell(tr, rate(r.d7, r.d7_base));
    cell(tr, rate(r.d30, r.d30_base));
  }, '최근 12주에 처음 연 기기가 없습니다.');

  const EVENTS = {
    first_open: '첫 실행', login_shown: '로그인 화면 봄', login_choice: '로그인 방법 고름', email_code_sent: '이메일 코드 보냄',
    login_done: '로그인 성공', login_failed: '로그인 실패', home_ready: '첫 화면 도착', app_open: '앱을 연 날', transaction_added: '거래 추가',
    import_done: '엑셀 가져오기', invite_created: '가족 초대 만듦', invite_accepted: '초대 수락',
    install_source: '설치한 경로', heard_from: '알게 된 경로', feature_used: '기능 사용',
  };
  const DETAILS = {
    email: '이메일', apple: 'Apple', google: 'Google', skip: '로그인 없이', manual: '직접', quick: '입력줄', receipt: '영수증', message: '카드 문자',
    send: '코드 보내기', verify: '코드 확인',
    friend: '지인 추천', search: '인터넷 검색', store: '앱 스토어', community: '카페·커뮤니티', social: 'SNS·영상', other: '기타',
    budget: '예산', statistics: '통계', recurring: '고정 지출', reconcile: '명세서 대사', export: '내보내기', rates: '환율', contact: '문의하기',
  };

  async function loadUse() {
    const since = new Date(Date.now() - Number($('adm-period').value) * 86400000).toISOString();
    let first = 0;
    await Promise.all([
      fill('adm-funnel', 4, async () => {
        const rows = await rpc('admin_funnel', { since });
        first = rows.length ? Number(rows[0].devices) : 0;
        return first ? rows : [];
      }, (tr, r) => {
        cell(tr, r.step);
        cell(tr, num(r.devices));
        cell(tr, Math.round(r.devices / first * 100) + '%');
        const bar = document.createElement('progress');
        bar.max = first;
        bar.value = r.devices;
        bar.setAttribute('aria-hidden', 'true'); // 옆 칸의 숫자와 같은 내용
        cell(tr, '').append(bar);
      }, '이 기간에 처음 연 기기가 없습니다.'),
      fill('adm-events', 3, () => rpc('admin_event_counts', { since }), (tr, r) => {
        cell(tr, (EVENTS[r.name] || r.name) + (r.detail ? ' · ' + (r.name === 'heard_from' && r.detail === 'skip' ? '답하지 않음' : DETAILS[r.detail] || r.detail) : ''));
        cell(tr, num(r.events));
        cell(tr, num(r.devices));
      }, '이 기간에 기록이 없습니다.'),
    ]);
  }
  $('adm-period').addEventListener('change', loadUse);

  async function loadCoupons() {
    const body = $('adm-coupons');
    try {
      const rows = await rpc('admin_coupons', { max_rows: 300 });
      body.replaceChildren();
      const now = Date.now();
      for (const c of rows) {
        const tr = document.createElement('tr');
        const expired = c.expires_at && Date.parse(c.expires_at) <= now;
        const full = c.used_count >= c.max_uses;
        cell(tr, c.code, 'mono');
        cell(tr, c.months + '개월');
        cell(tr, c.used_count + ' / ' + c.max_uses);
        cell(tr, day(c.expires_at));
        cell(tr, expired ? '막힘·기한 지남' : full ? '다 씀' : '쓸 수 있음', expired || full ? 'dim' : 'ok');
        cell(tr, c.note);
        cell(tr, day(c.created_at));
        const td = cell(tr, '');
        if (!expired && !full) {
          const b = document.createElement('button');
          b.type = 'button';
          b.className = 'link';
          b.textContent = '막기';
          b.addEventListener('click', () => stopCoupon(c.code));
          td.append(b);
        }
        body.append(tr);
      }
      if (!rows.length) { const tr = document.createElement('tr'); cell(tr, '아직 쿠폰이 없습니다.').colSpan = 8; body.append(tr); }
    } catch (e) { if (e.message !== 'signed out') err(serverError(e)); }
  }

  async function loadGrants() {
    const body = $('adm-grants');
    try {
      const rows = await rpc('admin_recent_grants', { max_rows: 100 });
      body.replaceChildren();
      for (const g of rows) {
        const tr = document.createElement('tr');
        cell(tr, g.email);
        cell(tr, g.source === 'coupon' ? '쿠폰 ' + (g.coupon_code || '') : '직접 지급', g.source === 'coupon' ? 'mono' : '');
        cell(tr, g.months + '개월');
        cell(tr, day(g.starts_at) + ' – ' + day(g.ends_at));
        cell(tr, g.note);
        body.append(tr);
      }
      if (!rows.length) { const tr = document.createElement('tr'); cell(tr, '아직 지급 내역이 없습니다.').colSpan = 5; body.append(tr); }
    } catch (e) { if (e.message !== 'signed out') err(serverError(e)); }
  }

  async function loadNoAds() {
    const body = $('adm-noads');
    try {
      const rows = await rpc('admin_no_ads_list', { max_rows: 300 });
      body.replaceChildren();
      for (const r of rows) {
        const tr = document.createElement('tr');
        cell(tr, r.email);
        cell(tr, r.store === 'admin' ? '관리자' : '구독 ' + r.store);
        cell(tr, day(r.updated_at));
        const td = cell(tr, '');
        if (r.store === 'admin') {
          const b = document.createElement('button');
          b.type = 'button';
          b.className = 'link';
          b.textContent = '광고 다시 켜기';
          b.addEventListener('click', () => setNoAds(r.email, false));
          td.append(b);
        }
        body.append(tr);
      }
      if (!rows.length) { const tr = document.createElement('tr'); cell(tr, '광고를 끈 계정이 없습니다.').colSpan = 4; body.append(tr); }
    } catch (e) { if (e.message !== 'signed out') err(serverError(e)); }
  }

  async function setNoAds(email, on) {
    if (!on && !confirm(email + ' 의 앱에 광고를 다시 보일까요?')) return;
    try {
      const noAds = await rpc('admin_set_no_ads', { email, on_off: on });
      msg(email + (noAds ? ' → 광고 없음' : ' → 광고 보임'));
      await loadNoAds();
    } catch (e) { if (e.message !== 'signed out') err(serverError(e)); }
  }

  async function stopCoupon(code) {
    if (!confirm(code + ' 쿠폰을 지금부터 못 쓰게 막을까요? 이미 받은 Plus 기간은 그대로입니다.')) return;
    try {
      await rpc('admin_stop_coupon', { coupon_code: code });
      msg(code + ' 쿠폰을 막았습니다.');
      await loadCoupons();
    } catch (e) { if (e.message !== 'signed out') err(serverError(e)); }
  }

  const int = id => { const v = $(id).value.trim(); return v === '' ? null : Number(v); };

  // ───── 로그인 ─────
  $('adm-email-form').addEventListener('submit', e => {
    e.preventDefault();
    const email = $('adm-email').value.trim();
    if (!MBAuth.isEmail(email)) { err(TEXT.bad_email); return; }
    busy(e.target, async () => {
      try {
        await api.sendCode(email, false);  // 관리 화면에서는 새 계정을 만들지 않는다
        $('adm-sent-to').textContent = email + ' 로 6자리 코드를 보냈습니다.';
        show('adm-email-form', false);
        show('adm-code-form', true);
        msg('');
        $('adm-code').focus();
      } catch (ex) { err(TEXT[api.authErrorKey(ex)]); }
    });
  });

  $('adm-code-form').addEventListener('submit', e => {
    e.preventDefault();
    const token = $('adm-code').value.replace(/\D/g, '');
    if (token.length !== 6) { err(TEXT.bad_code); return; }
    busy(e.target, async () => {
      try {
        await api.verifyCode($('adm-email').value.trim(), token);
        $('adm-code').value = '';
        show('adm-code-form', false);
        show('adm-email-form', true);
        msg('');
        await render();
      } catch (ex) { err(TEXT[api.authErrorKey(ex)]); }
    });
  });

  $('adm-back').addEventListener('click', () => {
    show('adm-code-form', false);
    show('adm-email-form', true);
    msg(''); err('');
  });

  for (const id of ['adm-signout', 'adm-denied-out']) {
    $(id).addEventListener('click', async () => { api.signOut(); msg('로그아웃했습니다.'); await render(); });
  }

  // ───── 쿠폰 만들기·지급 ─────
  $('adm-new-form').addEventListener('submit', e => {
    e.preventDefault();
    const months = int('adm-months'), count = int('adm-count'), uses = int('adm-uses'), days = int('adm-days');
    if (!(months >= 1 && months <= 24)) { err('기간은 1~24개월로 넣어 주세요.'); return; }
    if (!(count >= 1 && count <= 100)) { err('장수는 1~100장으로 넣어 주세요.'); return; }
    if (!(uses >= 1)) { err('쓸 수 있는 사람 수는 1 이상으로 넣어 주세요.'); return; }
    busy(e.target, async () => {
      try {
        const codes = await rpc('admin_new_coupons', {
          months, how_many: count, max_uses: uses, valid_days: days, note: $('adm-note').value.trim(),
        });
        $('adm-made-codes').textContent = codes.join('\n');
        show('adm-made', true);
        msg(codes.length + '장을 만들었습니다.');
        await loadCoupons();
      } catch (ex) { if (ex.message !== 'signed out') err(serverError(ex)); }
    });
  });

  $('adm-copy').addEventListener('click', async () => {
    try {
      await navigator.clipboard.writeText($('adm-made-codes').textContent);
      msg('복사했습니다.');
    } catch (_) { err('복사하지 못했습니다. 코드를 직접 선택해 복사해 주세요.'); }
  });

  $('adm-give-form').addEventListener('submit', e => {
    e.preventDefault();
    const email = $('adm-give-email').value.trim();
    const months = int('adm-give-months');
    if (!MBAuth.isEmail(email)) { err(TEXT.bad_email); return; }
    if (!(months >= 1 && months <= 24)) { err('기간은 1~24개월로 넣어 주세요.'); return; }
    if (!confirm(email + ' 에게 ' + months + '개월을 줄까요?')) return;
    busy(e.target, async () => {
      try {
        const ends = await rpc('admin_give_premium', { email, months, note: $('adm-give-note').value.trim() });
        msg(email + ' → ' + day(ends) + '까지 Plus');
        $('adm-give-email').value = '';
        $('adm-give-note').value = '';
        await loadGrants();
      } catch (ex) { if (ex.message !== 'signed out') err(serverError(ex)); }
    });
  });

  $('adm-ads-form').addEventListener('submit', e => {
    e.preventDefault();
    const email = $('adm-ads-email').value.trim();
    if (!MBAuth.isEmail(email)) { err(TEXT.bad_email); return; }
    busy(e.target, async () => {
      await setNoAds(email, true);
      $('adm-ads-email').value = '';
    });
  });

  api.fromLink().then(ok => { if (!ok) err('메일의 링크가 맞지 않거나 시간이 지났습니다. 코드로 로그인해 주세요.'); return render(); });
})();
