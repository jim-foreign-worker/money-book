"""머니북 홈페이지(moneybookplus.com) 빌드.

    python3 website/build.py      → website/public/ (ko: /, en: /en/, vi: /vi/)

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
LANGS = {'ko': '한국어', 'en': 'English', 'vi': 'Tiếng Việt'}
ROOT = Path(__file__).parent
SRC, OUT = ROOT / 'src', ROOT / 'public'
ICON = ROOT.parent / 'flutter_app' / 'tool' / 'app_icon' / 'icon_full.png'

# 약관·개인정보처리방침에 들어가는 사업자 정보. 비어 있으면 로컬 빌드는 '[미정]'으로 표시하고,
# GitHub Actions(CI) 빌드는 멈춘다 — 빈칸이 있는 약관이 공개되지 않도록.
BUSINESS = {
    'name': 'Studio417',
    'owner': None,          # 대표자 이름
    'reg_no': None,         # 사업자등록번호 (000-00-00000)
    'address': None,        # 사업장 주소
    'email': None,          # 문의·개인정보 요청 이메일
    'officer': None,        # 개인정보 보호책임자 이름 (대표자와 같아도 된다)
}
LEGAL_EFFECTIVE = '2026-12-07'  # 약관·방침 시행일. 내용을 바꾸면 고친다.
LEGAL_PAGES = ['terms', 'privacy', 'delete-account']  # src/legal/<언어>/<이름>.html

DOWNLOADS = [
    {'key': 'android', 'os': 'Android', 'req': 'Android 7.0+', 'label': 'download.android', 'url': None},
    {'key': 'ios', 'os': 'iPhone · iPad', 'req': 'iOS 15+', 'label': 'download.ios', 'url': None},
    {'key': 'mac', 'os': 'Mac', 'req': 'macOS 12+', 'label': 'download.mac', 'url': None},
    {'key': 'windows', 'os': 'Windows', 'req': 'Windows 10+', 'label': 'download.windows', 'url': None},
]


def path_for(lang):
    return '/' if lang == 'ko' else f'/{lang}/'


def render(template, strings, lang, page=''):
    """page: '' 면 첫 화면, 'terms/' 처럼 주면 그 하위 페이지."""
    here = path_for(lang) + page
    root = '../' * here.strip('/').count('/') + ('../' if here.strip('/') else '')
    home = root + path_for(lang).lstrip('/') or './'

    def t(key):
        return strings[key][lang]  # 문구에는 <br> 만 쓰므로 그대로 넣는다

    current = ' aria-current="true"'
    items = ''.join(
        f'<a href="{root}{(path_for(code) + page).lstrip("/")}" hreflang="{code}" lang="{code}"'
        f'{current if code == lang else ""}>{name}</a>'
        for code, name in LANGS.items())
    globe = ('<svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true" fill="none" stroke="currentColor" '
             'stroke-width="1.8"><circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3c2.5 2.6 3.8 5.6 3.8 9s-1.3 6.4-3.8 9'
             'c-2.5-2.6-3.8-5.6-3.8-9S9.5 5.6 12 3z"/></svg>')
    lang_links = f'<summary>{globe}<span>Language</span></summary><div class="lang-menu">{items}</div>'
    hreflang = '\n'.join(
        [f'<link rel="alternate" hreflang="{code}" href="{SITE}{path_for(code)}{page}">' for code in LANGS]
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
        'hreflang': hreflang, 'downloads': '\n        '.join(cards), 'effective': LEGAL_EFFECTIVE,
        'year': '2010',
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
    missing = [k for k, v in strings.items() if set(v) != set(LANGS)]
    if missing:
        raise SystemExit(f'세 언어가 다 있지 않은 문구: {missing}')
    assets = OUT / 'assets'
    assets.mkdir(parents=True, exist_ok=True)
    shutil.copy(SRC / 'style.css', assets / 'style.css')
    # 앱 화면 캡처(언어별). 만드는 법은 flutter_app/tool/demo_data/make_demo.py 참고
    shutil.copytree(SRC / 'screens', assets / 'screens', dirs_exist_ok=True)
    icons(assets)
    for lang in LANGS:
        target = OUT / path_for(lang).strip('/') / 'index.html'
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(render(template, strings, lang), encoding='utf-8')
    legal = (SRC / 'legal.html').read_text(encoding='utf-8')
    for name in LEGAL_PAGES:
        for lang in LANGS:
            body = (SRC / 'legal' / lang / f'{name}.html').read_text(encoding='utf-8')
            page = legal.replace('{{content}}', body).replace('{{page}}', name.replace('-', '_'))
            target = OUT / path_for(lang).strip('/') / name / 'index.html'
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(render(page, strings, lang, f'{name}/'), encoding='utf-8')
    missing_biz = [k for k, v in BUSINESS.items() if not v]
    if missing_biz:
        if os.environ.get('CI'):
            raise SystemExit(f'build.py 의 BUSINESS 가 비어 있다: {missing_biz}. 채우기 전에는 배포하지 않는다.')
        print('주의: 약관에 들어갈 사업자 정보가 비어 있다 →', ', '.join(missing_biz))
    (OUT / 'CNAME').write_text('moneybookplus.com\n')  # GitHub Pages 사용자 도메인
    print('built', ', '.join(str(OUT / path_for(l).strip('/')) for l in LANGS))


if __name__ == '__main__':
    main()
