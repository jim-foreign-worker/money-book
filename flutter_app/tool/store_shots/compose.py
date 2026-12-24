"""스토어 스크린샷 꾸미기: 원본 화면 위에 제목·부제를 얹은 이미지를 만든다.

    python3 tool/store_shots/compose.py <원본 폴더> <출력 폴더> <iphone|ipad|android|windows> [언어]
    python3 tool/store_shots/compose.py play <출력 폴더>

언어를 빼면 한국어(ko). 한국어는 파일 이름(확장자 뺀 것)이 CAPTIONS 의 키와 같아야 하고(예: 01_거래.png),
다른 언어는 파일 이름 앞 두 자리(01~04)로 문구를 찾는다(예: en/01.png).
크기: iPhone 6.9" 1320×2868, iPad 13" 2064×2752 (App Store Connect 가 받는 크기).
android: Google Play 휴대폰용 1080×1920(긴 변이 짧은 변의 2배를 넘으면 안 된다). 원본은 안드로이드 에뮬레이터 화면.
play: Google Play 아이콘(512×512)과 언어별 대표 이미지(1024×500).
windows: Microsoft Store 용 1920×1080 가로. iPad 원본(같은 Flutter 화면)을 쓰되 맨 위 iPadOS 상태 표시줄은 잘라낸다.
"""
import sys
import unicodedata
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

SIZES = {'iphone': (1320, 2868), 'ipad': (2064, 2752), 'android': (1080, 1920), 'windows': (1920, 1080)}
IPAD_STATUS_BAR = 48  # iPad 13" 원본(2배)의 상태 표시줄 높이(px)
BG_TOP, BG_BOTTOM = (0, 107, 94), (0, 77, 68)  # 앱 대표색(짙은 청록)
FONT = '/System/Library/Fonts/AppleSDGothicNeo.ttc'
# 라틴 문자 언어(베트남어 성조 포함)는 SF 로 쓴다. 고딕네오는 베트남어 겹친 성조가 어색하다.
LATIN_FONT = '/System/Library/Fonts/SFNS.ttf'
JA_FONT = '/System/Library/Fonts/ヒラギノ角ゴシック W{}.ttc'  # 고딕네오는 일본어 한자·가나 모양이 어색하다

CAPTIONS = {
    '01_거래': ('한 줄이면 기록 끝', '"커피 4,000원"처럼 적기만 하세요'),
    '02_달력': ('하루하루 한눈에', '달력으로 보는 우리 집 지출'),
    '03_통계': ('어디에 썼는지 저절로', '분류별 통계와 예산 알림'),
    '04_자산': ('통장·카드·현금을 한곳에', '총자산과 부채를 바로 확인'),
}

# 다른 언어: 파일 이름 앞 두 자리 → (제목, 부제). 문구는 docs/STORE_LISTING.md 의 소개와 맞춘다.
LOCALIZED = {
    'en': {
        '01': ('Log it in one line', 'Just type "Coffee 4.50"'),
        '02': ('Every day at a glance', 'See your spending on a calendar'),
        '03': ('Know where it went', 'Category stats and budget alerts'),
        '04': ('All your money in one place', 'Bank, cards and cash, with net worth at a glance'),
    },
    'id': {
        '01': ('Catat dalam satu baris', 'Cukup ketik "kopi 25.000"'),
        '02': ('Lihat tiap hari sekilas', 'Pengeluaran keluarga di kalender'),
        '03': ('Tahu ke mana uangmu pergi', 'Statistik per kategori dan pengingat anggaran'),
        '04': ('Semua uang di satu tempat', 'Rekening, kartu, dan tunai dengan total aset'),
    },
    'vi': {
        '01': ('Ghi chép chỉ một dòng', 'Chỉ cần gõ "Cà phê 40.000đ"'),
        '02': ('Mỗi ngày trong nháy mắt', 'Xem chi tiêu gia đình trên lịch'),
        '03': ('Biết tiền đã đi đâu', 'Thống kê theo danh mục và cảnh báo ngân sách'),
        '04': ('Mọi khoản tiền ở một nơi', 'Tài khoản, thẻ, tiền mặt và tổng tài sản'),
    },
    'es': {
        '01': ('Anota en una sola línea', 'Solo escribe "café 3 €"'),
        '02': ('Cada día de un vistazo', 'Tus gastos en un calendario'),
        '03': ('Sabe en qué se va tu dinero', 'Estadísticas por categoría y avisos de presupuesto'),
        '04': ('Todo tu dinero en un lugar', 'Cuentas, tarjetas y efectivo con tu patrimonio'),
    },
    'ja': {
        '01': ('1行で記録完了', '「コーヒー 500円」と書くだけ'),
        '02': ('毎日の支出がひと目で', 'カレンダーでわが家の支出を確認'),
        '03': ('何に使ったか自動で整理', 'カテゴリ別の統計と予算のお知らせ'),
        '04': ('口座・カード・現金をひとつに', '総資産と負債もすぐ確認'),
    },
    'tr': {
        '01': ('Tek satırda kaydet', '"kahve 60 TL" yazman yeterli'),
        '02': ('Her gün bir bakışta', 'Harcamaların takvimde'),
        '03': ('Paranın nereye gittiğini gör', 'Kategori istatistikleri ve bütçe uyarıları'),
        '04': ('Tüm paran tek yerde', 'Hesaplar, kartlar ve nakit, toplam varlıkla'),
    },
    'fr': {
        '01': ('Notez en une ligne', 'Tapez simplement « café 3,50 € »'),
        '02': ('Chaque jour en un coup d\'œil', 'Vos dépenses sur un calendrier'),
        '03': ('Sachez où va votre argent', 'Statistiques par catégorie et alertes budget'),
        '04': ('Tout votre argent au même endroit', 'Comptes, cartes et espèces, avec votre patrimoine'),
    },
}

LANG = 'ko'


def font(size, bold):
    if LANG == 'ja':
        return ImageFont.truetype(JA_FONT.format(6 if bold else 3), size)
    if LANG != 'ko':
        f = ImageFont.truetype(LATIN_FONT, size)
        f.set_variation_by_name('Bold' if bold else 'Regular')
        return f
    # AppleSDGothicNeo.ttc: 0=Regular … 6=Bold (index 는 macOS 버전에 따라 같다)
    return ImageFont.truetype(FONT, size, index=6 if bold else 0)


def fitted(text, size, bold, max_w):
    """한 줄에 안 들어가면 글자 크기를 줄인다(언어마다 문구 길이가 다르다)."""
    f = font(size, bold)
    while f.getlength(text) > max_w and size > 20:
        size -= 2
        f = font(size, bold)
    return f


def gradient(w, h):
    img = Image.new('RGB', (w, h))
    d = ImageDraw.Draw(img)
    for y in range(h):
        t = y / (h - 1)
        d.line([(0, y), (w, y)], fill=tuple(round(a + (b - a) * t) for a, b in zip(BG_TOP, BG_BOTTOM)))
    return img


def rounded(img, r):
    mask = Image.new('L', img.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, *img.size], r, fill=255)
    out = Image.new('RGBA', img.size)
    out.paste(img, (0, 0), mask)
    return out


def compose(src, title, sub, kind):
    W, H = SIZES[kind]
    canvas = gradient(W, H).convert('RGBA')
    d = ImageDraw.Draw(canvas)
    phone = kind in ('iphone', 'android')
    s = W / 1320 if phone else W / 1650
    tf = fitted(title, round(96 * s), True, W * 0.9)
    sf = fitted(sub, round(54 * s), False, W * 0.9)
    top = round((150 if kind != 'android' else 100) * s)
    d.text((W / 2, top), title, font=tf, fill='white', anchor='mt')
    d.text((W / 2, top + round(140 * s)), sub, font=sf, fill=(220, 240, 236), anchor='mt')

    shot = Image.open(src).convert('RGB')
    area_top = top + round(290 * s)
    max_w, max_h = W * (0.80 if phone else 0.84), H - area_top - round(40 * s)
    k = min(max_w / shot.width, max_h / shot.height)
    shot = shot.resize((round(shot.width * k), round(shot.height * k)), Image.LANCZOS)
    shot = rounded(shot, round((70 if phone else 40) * s))
    x = (W - shot.width) // 2
    shadow = Image.new('RGBA', canvas.size, (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle([x, area_top + 20, x + shot.width, area_top + 20 + shot.height],
                                             round(70 * s), fill=(0, 0, 0, 110))
    canvas = Image.alpha_composite(canvas, shadow.filter(ImageFilter.GaussianBlur(30)))
    canvas.alpha_composite(shot, (x, area_top))
    return canvas.convert('RGB')


def compose_windows(src, title, sub):
    """가로 화면: 왼쪽에 제목·부제, 오른쪽에 앱 화면."""
    W, H = SIZES['windows']
    canvas = gradient(W, H).convert('RGBA')
    d = ImageDraw.Draw(canvas)
    shot = Image.open(src).convert('RGB')
    shot = shot.crop((0, IPAD_STATUS_BAR, shot.width, shot.height))
    k = (H - 120) / shot.height
    shot = shot.resize((round(shot.width * k), round(shot.height * k)), Image.LANCZOS)
    shot = rounded(shot, 28)
    x, y = W - shot.width - 110, 60
    shadow = Image.new('RGBA', canvas.size, (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle([x, y + 16, x + shot.width, y + 16 + shot.height], 28, fill=(0, 0, 0, 110))
    canvas = Image.alpha_composite(canvas, shadow.filter(ImageFilter.GaussianBlur(24)))
    canvas.alpha_composite(shot, (x, y))
    left, text_w = 110, x - 110 - 90
    tf = fitted(title, 84, True, text_w)
    sf = fitted(sub, 44, False, text_w)
    d = ImageDraw.Draw(canvas)
    d.text((left, H / 2 - 20), title, font=tf, fill='white', anchor='ls')
    d.text((left, H / 2 + 50), sub, font=sf, fill=(220, 240, 236), anchor='ls')
    return canvas.convert('RGB')


APP_NAME = {
    'ko': '머니북 플러스',
}


def play_graphics(out_dir):
    """아이콘 512×512(모서리는 Play 가 둥글게 자른다)와 언어별 대표 이미지 1024×500."""
    global LANG
    out_dir.mkdir(parents=True, exist_ok=True)
    icon = Image.open(Path(__file__).parents[1] / 'app_icon' / 'icon_full.png').convert('RGB')
    icon.resize((512, 512), Image.LANCZOS).save(out_dir / 'icon_512.png')
    for LANG in ['ko', *LOCALIZED]:
        W, H = 1024, 500
        title, sub = CAPTIONS['01_거래'] if LANG == 'ko' else LOCALIZED[LANG]['01']
        canvas = gradient(W, H).convert('RGBA')
        size = 260
        art = rounded(icon.resize((size, size), Image.LANCZOS), 58)
        x, y = 90, (H - size) // 2
        shadow = Image.new('RGBA', canvas.size, (0, 0, 0, 0))
        ImageDraw.Draw(shadow).rounded_rectangle([x, y + 10, x + size, y + 10 + size], 58, fill=(0, 0, 0, 100))
        canvas = Image.alpha_composite(canvas, shadow.filter(ImageFilter.GaussianBlur(16)))
        canvas.alpha_composite(art, (x, y))
        d = ImageDraw.Draw(canvas)
        left, text_w = x + size + 60, W - (x + size + 60) - 70
        name = APP_NAME.get(LANG, 'MoneyBook Plus')
        d.text((left, 172), name, font=fitted(name, 40, True, text_w), fill=(190, 226, 219), anchor='ls')
        d.text((left, 258), title, font=fitted(title, 64, True, text_w), fill='white', anchor='ls')
        d.text((left, 322), sub, font=fitted(sub, 34, False, text_w), fill=(220, 240, 236), anchor='ls')
        canvas.convert('RGB').save(out_dir / f'feature_{LANG}.png')
        print('만듦:', out_dir / f'feature_{LANG}.png')


def main():
    global LANG
    if sys.argv[1] == 'play':
        play_graphics(Path(sys.argv[2]))
        return
    src_dir, out_dir, kind = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
    LANG = sys.argv[4] if len(sys.argv) > 4 else 'ko'
    captions = CAPTIONS if LANG == 'ko' else LOCALIZED[LANG]
    out_dir.mkdir(parents=True, exist_ok=True)
    for src in sorted(src_dir.glob('*.png')):
        stem = unicodedata.normalize('NFC', src.stem)  # macOS 파일 이름은 한글이 풀어 쓴(NFD) 꼴이다
        key = stem if LANG == 'ko' else stem[:2]
        if key not in captions:
            print('건너뜀(문구 없음):', src.name)
            continue
        img = compose_windows(src, *captions[key]) if kind == 'windows' else compose(src, *captions[key], kind)
        assert img.size == SIZES[kind]
        img.save(out_dir / src.name)
        print('만듦:', out_dir / src.name, img.size)


if __name__ == '__main__':
    main()
