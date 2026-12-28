"""머니북 홈페이지(moneybookplus.com) 빌드.

    python3 website/build.py      → website/public/ (ko: /, 나머지: /<언어>/ — LANGS 참고)

src/index.html 의 {{키}} 를 src/strings.json 의 언어별 문구로 바꾼다. 아이콘은 앱 아이콘 원본에서 만든다(Pillow 필요).
다운로드 주소가 정해지면 아래 DOWNLOADS 의 url 을 채운다(None 이면 '출시 예정').
휴대폰(Android·iPhone·iPad)으로 열면 그 기기의 스토어 하나만 보이고, 첫 화면 다운로드 버튼도 그 스토어로 바로 간다.
"""
import html
import json
import os
import re
import shutil
from pathlib import Path

from PIL import Image, ImageDraw

SITE = 'https://moneybookplus.com'
LANGS = {'ko': '한국어', 'en': 'English', 'vi': 'Tiếng Việt', 'zh': '简体中文', 'ja': '日本語', 'th': 'ไทย',
         'id': 'Bahasa Indonesia', 'ru': 'Русский', 'es': 'Español', 'pt': 'Português', 'tr': 'Türkçe', 'fr': 'Français'}
# 약관·방침은 이 언어들만 있다. 나머지 언어 페이지는 영어판으로 잇는다(번역은 검토를 거쳐 따로 넣는다).
LEGAL_LANGS = ['ko', 'en', 'vi']
ROOT = Path(__file__).parent
SRC, OUT = ROOT / 'src', ROOT / 'public'
ICON = ROOT.parent / 'flutter_app' / 'tool' / 'app_icon' / 'icon_full.png'

# 약관·개인정보처리방침에 들어가는 사업자 정보. 비어 있으면 로컬 빌드는 '[미정]'으로 표시하고,
# GitHub Actions(CI) 빌드는 멈춘다 — 빈칸이 있는 약관이 공개되지 않도록.
BUSINESS = {
    'name': 'Studio417',
    'owner': '유지명',       # 대표자 이름
    'reg_no': '599-36-01401',  # 사업자등록번호
    'address': '경기도 하남시 덕산로 60',  # 사업장 주소
    'email': 'studio417developer@gmail.com',  # 문의·개인정보 요청 이메일
    'officer': '유지명',  # 개인정보 보호책임자 이름
}
LEGAL_EFFECTIVE = '2026-12-12'  # 약관·방침 시행일. 내용을 바꾸면 고친다.
LEGAL_PAGES = ['terms', 'delete-account']  # src/legal/<언어>/<이름>.html
# 처리방침은 모든 앱 공통 문서로 합쳤다(원본: studio417-homepage 저장소). 배포된 앱·스토어·Google 로그인 화면이
# 옛 주소(/privacy/, /en/privacy/, /vi/privacy/)를 쓰므로 지우지 않고, 열면 새 주소로 보낸다.
PRIVACY_REDIRECTS = {'ko': 'https://studio417.com/ko/privacy/', 'en': 'https://studio417.com/privacy/',
                     'vi': 'https://studio417.com/privacy/'}


def cloud_config():
    """계정 페이지가 부를 Supabase 주소와 공개(publishable) 키.
    GitHub Actions 는 저장소 변수(Settings → Variables: MB_SUPABASE_URL, MB_SUPABASE_KEY)에서,
    이 컴퓨터는 앱과 같은 flutter_app/cloud.json(저장소에 올리지 않음)에서 읽는다.
    공개 키는 브라우저에 보이는 키다(권한은 DB 의 RLS 가 막는다). 비밀(secret) 키는 절대 넣지 않는다.
    둘 다 없으면 계정 페이지는 '준비 중'으로 나온다."""
    url, key = os.environ.get('MB_SUPABASE_URL', ''), os.environ.get('MB_SUPABASE_KEY', '')
    local = ROOT.parent / 'flutter_app' / 'cloud.json'
    if not (url and key) and local.exists():
        data = json.loads(local.read_text(encoding='utf-8'))
        url, key = data.get('MB_SUPABASE_URL', ''), data.get('MB_SUPABASE_KEY', '')
    if key.startswith('sb_secret_') or '"role":"service_role"' in key:
        raise SystemExit('홈페이지에 비밀 키를 넣으려 했다. 공개(publishable) 키만 쓴다.')
    if url and not re.fullmatch(r'https://[a-z0-9-]+\.supabase\.co', url):
        raise SystemExit(f'MB_SUPABASE_URL 모양이 이상하다: {url}')
    return url, key

DOWNLOADS = [
    {'key': 'android', 'os': 'Android', 'req': 'Android 7.0+', 'label': 'download.android', 'url': None},
    {'key': 'ios', 'os': 'iPhone · iPad', 'req': 'iOS 15.5+', 'label': 'download.ios',
     'url': 'https://apps.apple.com/app/id6847142923'},  # 나라 없는 주소: 여는 사람의 나라 스토어로 간다
    {'key': 'mac', 'os': 'Mac', 'req': 'macOS 12+', 'label': 'download.mac',
     # 늘 최신 DMG. 배포할 때 fetch_mac_dmg.py 가 GitHub Releases 에서 가져와 함께 올린다(이미 설치한 앱은 Sparkle 이 스스로 업데이트)
     'url': '/download/MoneyBook.dmg'},
    {'key': 'windows', 'os': 'Windows', 'req': 'Windows 10+', 'label': 'download.windows', 'url': None},
]


def path_for(lang):
    return '/' if lang == 'ko' else f'/{lang}/'


def render(template, strings, lang, page='', extra=None, langs=None):
    """page: '' 면 첫 화면, 'terms/' 처럼 주면 그 하위 페이지. langs: 이 페이지가 있는 언어(언어 메뉴·hreflang)."""
    langs = langs or list(LANGS)
    here = path_for(lang) + page
    root = '../' * here.strip('/').count('/') + ('../' if here.strip('/') else '')
    home = root + path_for(lang).lstrip('/') or './'

    def t(key):
        return strings[key][lang]  # 문구에는 <br> 만 쓰므로 그대로 넣는다

    current = ' aria-current="true"'
    items = ''.join(
        f'<a href="{root}{(path_for(code) + page).lstrip("/")}" hreflang="{code}" lang="{code}"'
        f'{current if code == lang else ""}>{name}</a>'
        for code, name in LANGS.items() if code in langs)
    globe = ('<svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true" fill="none" stroke="currentColor" '
             'stroke-width="1.8"><circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3c2.5 2.6 3.8 5.6 3.8 9s-1.3 6.4-3.8 9'
             'c-2.5-2.6-3.8-5.6-3.8-9S9.5 5.6 12 3z"/></svg>')
    lang_links = f'<summary>{globe}<span>Language</span></summary><div class="lang-menu">{items}</div>'
    hreflang = '\n'.join(
        [f'<link rel="alternate" hreflang="{code}" href="{SITE}{path_for(code)}{page}">' for code in langs]
        + [f'<link rel="alternate" hreflang="x-default" href="{SITE}/en/{page}">',
           f'<link rel="canonical" href="{SITE}{here}">'])
    cards = []
    for d in DOWNLOADS:
        if d['url']:
            button = f'<a class="btn primary" href="{html.escape(d["url"])}">{t(d["label"])}</a>'
        else:
            button = f'<a class="btn" aria-disabled="true">{t("download.soon")}</a>'
        url_attr = f' data-url="{html.escape(d["url"])}"' if d['url'] else ''
        cards.append(f'<div class="dl" data-os="{d["key"]}"{url_attr}><span class="os">{d["os"]}</span><p class="req">{d["req"]}</p>{button}</div>')
    special = {
        'lang': lang, 'root': root, 'self': home, 'langswitch': lang_links,
        'legal': home if lang in LEGAL_LANGS else root + 'en/',
        'shots': lang if (SRC / 'screens' / lang).is_dir() else 'en',
        'hreflang': hreflang, 'downloads': '\n        '.join(cards), 'effective': LEGAL_EFFECTIVE,
        'year': '2010',
        **(extra or {}),
    }
    for key, value in BUSINESS.items():
        special[f'biz.{key}'] = html.escape(value) if value else f'[{t("legal.missing")}: {key}]'
    template = template.replace('{{footer}}', (SRC / 'footer.html').read_text(encoding='utf-8'))

    def sub(m):
        key = m.group(1)
        if key in special:
            return special[key]
        if key not in strings:
            raise KeyError(f'strings.json 에 없는 키: {key}')
        value = t(key)
        # meta 태그 속성값에는 <br> 없이, 따옴표는 이스케이프
        return html.escape(value.replace('<br>', ' ')) if key.startswith('meta.') else value

    return re.sub(r'\{\{([\w.]+)\}\}', sub, template)


def icons(assets):
    src = Image.open(ICON).convert('RGBA')

    def rounded(size):
        im = src.resize((size, size), Image.LANCZOS)
        mask = Image.new('L', (size, size), 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, size - 1, size - 1), round(size * 0.225), fill=255)
        im.putalpha(mask)
        return im

    rounded(128).save(assets / 'icon-128.png')
    rounded(64).save(assets / 'favicon.png')
    src.resize((180, 180), Image.LANCZOS).convert('RGB').save(assets / 'icon-180.png')  # iOS 가 모서리를 깎는다
    # 공유 미리보기(1200×630): 레드 배경에 아이콘
    og = Image.new('RGB', (1200, 630), (0xCE, 0x11, 0x30))
    og.paste(rounded(360), (420, 135), rounded(360))
    og.save(assets / 'og.png')


def main():
    template = (SRC / 'index.html').read_text(encoding='utf-8')
    strings = json.loads((SRC / 'strings.json').read_text(encoding='utf-8'))
    auth_js = (SRC / 'auth.js').read_text(encoding='utf-8')
    if any(f"'{code}'" not in auth_js.split('MAIL_LANGS = [', 1)[1].split(']', 1)[0] for code in LANGS):
        raise SystemExit('auth.js 의 MAIL_LANGS 에 LANGS 언어가 다 있지 않다(가입 메일 언어)')
    missing = [k for k, v in strings.items() if set(v) != set(LANGS)]
    if missing:
        raise SystemExit(f'모든 언어가 다 있지 않은 문구: {missing}')
    assets = OUT / 'assets'
    assets.mkdir(parents=True, exist_ok=True)
    shutil.copy(SRC / 'style.css', assets / 'style.css')
    # 앱 화면 캡처(언어별). 만드는 법은 flutter_app/tool/demo_data/make_demo.py 참고
    shutil.copytree(SRC / 'screens', assets / 'screens', dirs_exist_ok=True)
    # Mac 앱 자동 업데이트 목록(Sparkle appcast). flutter_app/tool/mac_release.sh publish 가 갱신한다.
    # PC 앱(Mac·Windows)의 자체 광고 칸 내용. 앱이 시작할 때 읽는다(flutter_app/lib/services/house_ads.dart).
    shutil.copytree(SRC / 'ads', OUT / 'ads', dirs_exist_ok=True)
    # 앱의 새 버전 안내·강제 업데이트(flutter_app/lib/services/app_update.dart).
    shutil.copytree(SRC / 'app', OUT / 'app', dirs_exist_ok=True)
    if (SRC / 'mac').is_dir():
        shutil.copytree(SRC / 'mac', OUT / 'mac', dirs_exist_ok=True)
    icons(assets)
    for lang in LANGS:
        target = OUT / path_for(lang).strip('/') / 'index.html'
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(render(template, strings, lang), encoding='utf-8')
    legal = (SRC / 'legal.html').read_text(encoding='utf-8')
    for name in LEGAL_PAGES:
        for lang in LEGAL_LANGS:
            body = (SRC / 'legal' / lang / f'{name}.html').read_text(encoding='utf-8')
            page = legal.replace('{{content}}', body).replace('{{page}}', name.replace('-', '_'))
            target = OUT / path_for(lang).strip('/') / name / 'index.html'
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(render(page, strings, lang, f'{name}/', langs=LEGAL_LANGS), encoding='utf-8')
    for lang, url in PRIVACY_REDIRECTS.items():
        title = strings['legal.privacy.title'][lang]
        target = OUT / path_for(lang).strip('/') / 'privacy' / 'index.html'
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(f'''<!DOCTYPE html>
<html lang="{lang}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{title}</title>
<link rel="canonical" href="{url}">
<meta http-equiv="refresh" content="0; url={url}">
</head>
<body><p><a href="{url}">{title}: {url}</a></p></body>
</html>
''', encoding='utf-8')
    # 계정·쿠폰 페이지
    url, key = cloud_config()
    for js in ('auth.js', 'account.js', 'admin.js'):
        shutil.copy(SRC / js, assets / js)
    account = (SRC / 'account.html').read_text(encoding='utf-8')
    for lang in LANGS:
        text = {k.split('.', 1)[1]: v[lang] for k, v in strings.items() if k.startswith('accjs.')}
        extra = {
            'supabase_url': html.escape(url), 'supabase_key': html.escape(key),
            'supabase_origin': url or "'none'",
            'account_js_text': json.dumps(text, ensure_ascii=False).replace('</', '<\\/'),
        }
        target = OUT / path_for(lang).strip('/') / 'account' / 'index.html'
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(render(account, strings, lang, 'account/', extra), encoding='utf-8')
    # 쿠폰 관리(관리자 전용, 한국어만). 권한은 서버가 막는다.
    admin = (SRC / 'admin.html').read_text(encoding='utf-8')
    target = OUT / 'admin' / 'coupons' / 'index.html'
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(render(admin, strings, 'ko', 'admin/coupons/', {
        'supabase_url': html.escape(url), 'supabase_key': html.escape(key), 'supabase_origin': url or "'none'",
    }), encoding='utf-8')
    if not (url and key):
        print('주의: Supabase 설정이 없어 계정 페이지가 \'준비 중\'으로 나온다')
    missing_biz = [k for k, v in BUSINESS.items() if not v]
    if missing_biz:
        if os.environ.get('CI'):
            raise SystemExit(f'build.py 의 BUSINESS 가 비어 있다: {missing_biz}. 채우기 전에는 배포하지 않는다.')
        print('주의: 약관에 들어갈 사업자 정보가 비어 있다 →', ', '.join(missing_biz))
    (OUT / 'CNAME').write_text('moneybookplus.com\n')  # GitHub Pages 사용자 도메인
    # 광고 판매처 인증(IAB app-ads.txt). 스토어 등록 정보의 개발자 웹사이트가 moneybookplus.com 이어야 AdMob 이 찾는다.
    # pub- 번호는 AdMob 게시자 ID(공개 값). f08c47fec0942fa0 은 Google 의 고정 인증 ID.
    # Google Search Console 소유권 확인(studio417developer, Google 로그인 브랜드 인증용). 지우면 확인이 풀린다.
    (OUT / 'googlefde608358bd7f673.html').write_text('google-site-verification: googlefde608358bd7f673.html')
    (OUT / 'app-ads.txt').write_text('google.com, pub-5328329108399877, DIRECT, f08c47fec0942fa0\n')
    print('built', ', '.join(str(OUT / path_for(l).strip('/')) for l in LANGS))


if __name__ == '__main__':
    main()
