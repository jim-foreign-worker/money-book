// 홈페이지 주소의 ?src=cafe 같은 채널 표시를 스토어 링크에 넘긴다(어느 채널에서 설치했는지 스토어의 합계로 본다).
// 정해 둔 이름만 받는다. 쿠키나 저장소에 남기지 않고, 이 페이지에서 연 링크에만 붙인다.
(root => {
  'use strict';
  // pt(App Store 제공자 번호)가 없으면 App Store 링크는 그대로 둔다: ct 만으로는 세지 못한다.
  function storeUrl(url, src, channels, pt) {
    if (!channels.includes(src)) return url;
    const u = new URL(url, 'https://moneybookplus.com');
    if (u.hostname === 'apps.apple.com' && pt) {
      u.searchParams.set('pt', pt);
      u.searchParams.set('ct', src);
      u.searchParams.set('mt', '8');
      return u.href;
    }
    if (u.hostname === 'play.google.com') {
      u.searchParams.set('referrer', 'utm_source=' + src);
      return u.href;
    }
    return url;
  }
  root.MBChannel = { storeUrl };
  if (typeof document === 'undefined') return;

  const grid = document.querySelector('.dl-grid');
  const src = new URLSearchParams(location.search).get('src');
  const channels = (grid?.dataset.channels || '').split(' ');
  if (!src || !channels.includes(src)) return;
  grid.querySelectorAll('.dl[data-url]').forEach(card => {
    const url = storeUrl(card.dataset.url, src, channels, grid.dataset.pt);
    card.dataset.url = url;
    card.querySelector('a.btn').href = url;
  });
  // 언어를 바꿔도 채널이 이어지게.
  document.querySelectorAll('.lang-menu a').forEach(a => { a.href = a.getAttribute('href') + '?src=' + src; });
})(globalThis);
