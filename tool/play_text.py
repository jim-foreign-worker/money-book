"""Google Play 등록 문구를 언어별 파일로 뽑는다: store_assets/play_text/<언어>/{title,short,full}.txt

    python3 tool/play_text.py

정본은 docs/STORE_LISTING.md(App Store 와 공용)이다. Play 첫 출시는 대상 연령이 13세 이상이라(PLAY_STORE.md §4)
자녀를 앞세운 문장만 여기서 빼거나 바꾼다. 글자 수 제한을 넘거나 자녀 문구가 남으면 멈춘다.
"""
import re
from pathlib import Path

ROOT = Path(__file__).parents[1]
DOC = (ROOT / 'docs/STORE_LISTING.md').read_text(encoding='utf-8')
OUT = ROOT / 'store_assets/play_text'

# 언어: (자녀 항목 줄의 시작, [(원문, 바꿀 말)], 남아 있으면 안 되는 말)
EDITS = {
    'ko': ('· 자녀와 함께', [('가족·연인·자녀를', '가족·연인을'), ('쓰지 않고, 자녀 화면에는 광고가 없습니다.', '쓰지 않습니다.')], '자녀|아이'),
    'en': ('· With your kids', [('invite family, a partner or your kids into', 'invite family or a partner into'), (", and kids' screens show none.", '.')], r'\bkid|child'),
    'vi': ('· Cùng con cái', [('gia đình, người thương hay con cái', 'gia đình hay người thương'), (', màn hình của trẻ không có quảng cáo.', '.')], 'con cái|trẻ'),
    'zh': ('· 和孩子一起', [('邀请家人、伴侣或孩子', '邀请家人或伴侣'), ('，孩子的界面没有广告。', '。')], '孩子|儿童'),
    'ja': ('· 子どもと一緒', [('家族・パートナー・子どもを', '家族・パートナーを'), ('広告に使わず、子どもの画面には広告がありません。', '広告に使いません。')], '子ども|子供'),
    'th': ('· ใช้กับลูก', [('เชิญครอบครัว คู่รัก หรือลูกมา', 'เชิญครอบครัวหรือคู่รักมา'), (' ค่าขนมลูก', ''), (' และหน้าจอของลูกไม่มีโฆษณา', '')], 'ลูก|เด็ก'),
    'id': ('· Bersama anak', [('keluarga, pasangan, atau anak ke', 'keluarga atau pasangan ke'), (', dan layar anak tanpa iklan.', '.')], r'\banak'),
    'ru': ('· С детьми', [('семью, партнёра или детей', 'семью или партнёра'), (', а на экранах детей рекламы нет.', '.')], 'дет[ея]|ребён'),
    'es': ('· Con tus hijos', [('a tu familia, tu pareja o tus hijos', 'a tu familia o a tu pareja'), (' y las pantallas de los niños no muestran anuncios.', '.')], 'hijo|niñ'),
    'pt': ('· Com as crianças', [('sua família, parceiro(a) ou filhos', 'sua família ou parceiro(a)'), (', e as telas das crianças não têm anúncios.', '.')], 'filho|criança'),
    'tr': ('· Çocuklarınla', [('aileni, partnerini veya çocuklarını', 'aileni veya partnerini'), (' ve çocuk ekranlarında reklam gösterilmez.', '.')], '[çÇ]ocu'),
    'fr': ('· Avec vos enfants', [('votre famille, votre partenaire ou vos enfants', 'votre famille ou votre partenaire'), (", et les écrans des enfants n'en affichent aucune.", '.')], 'enfant'),
}


def table_row(name, col):
    row = next(l for l in DOC.splitlines() if l.startswith(f'| {name}'))
    return [c.strip() for c in row.strip('|').split('|')][col]


def block(lang):
    """언어 구역(### … (xx) 부터 다음 ###/## 까지)."""
    start = re.search(rf'^### .*\({lang}\)$', DOC, re.M).end()
    return re.split(r'^#{2,3} ', DOC[start:], maxsplit=1, flags=re.M)[0]


def section(text, pattern):
    """#### 제목이 pattern 인 칸의 본문. 글자 수 줄("(29/30)", "28/30", "(App Store …) — 28 chars")은 뺀다."""
    m = re.search(rf'^#### [^\n]*(?:{pattern})[^\n]*\n(.*?)(?=^#### |\Z)', text, re.M | re.S)
    lines = m.group(1).strip().split('\n')
    if re.fullmatch(r'\(?(\d+ ?/ ?\d+).*|\(.*≤.*\).*chars', lines[0]):
        lines = lines[1:]
    return '\n'.join(lines).strip().removesuffix('---').strip()


def listing(lang):
    if lang in ('ko', 'en', 'vi'):
        col = {'ko': 2, 'en': 3, 'vi': 4}[lang]
        full = re.search(rf'^### {lang}\n(.*?)(?=^##)', DOC, re.M | re.S).group(1).strip()
        return table_row('앱 이름', col), table_row('간단한 설명', col), full
    b = block(lang)
    if lang == 'th':
        cell = lambda name: next(l for l in b.splitlines() if l.startswith(f'| {name}')).strip('|').split('|')[3].strip()
        return cell('App name'), cell('Short description'), section(b, 'Full description')
    if lang == 'zh':
        return section(b, 'App 名称'), section(b, '简短说明'), section(b, '完整说明')
    if lang == 'ja':
        return section(b, 'アプリ名'), section(b, '簡単な説明'), section(b, r'4\. 説明')
    return section(b, 'Name'), section(b, 'Short description'), section(b, 'Description')


for lang, (bullet, swaps, banned) in EDITS.items():
    title, short, full = listing(lang)
    kept = [l for l in full.split('\n') if not l.startswith(bullet)]
    assert len(kept) == len(full.split('\n')) - 1, (lang, '자녀 항목을 찾지 못함')
    full = '\n'.join(kept)
    for old, new in swaps:
        assert full.count(old) == 1, (lang, old)
        full = full.replace(old, new)
    for text, limit in ((title, 30), (short, 80), (full, 4000)):
        assert 0 < len(text) <= limit, (lang, len(text), limit, text[:60])
        assert not re.search(banned, text, re.I), (lang, re.search(banned, text, re.I))
    out = OUT / lang
    out.mkdir(parents=True, exist_ok=True)
    for name, text in (('title', title), ('short', short), ('full', full)):
        (out / f'{name}.txt').write_text(text + '\n', encoding='utf-8')
    print(lang, len(title), len(short), len(full), '|', title, '|', short)
