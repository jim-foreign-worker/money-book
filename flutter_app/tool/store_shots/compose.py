"""스토어 스크린샷 꾸미기: 원본 화면 위에 제목·부제를 얹은 이미지를 만든다.

    python3 tool/store_shots/compose.py <원본 폴더> <출력 폴더> <iphone|ipad>

원본 폴더의 파일 이름(확장자 뺀 것)이 CAPTIONS 의 키와 같아야 한다(예: 01_거래.png).
크기: iPhone 6.9" 1320×2868, iPad 13" 2064×2752 (App Store Connect 가 받는 크기).
"""
import sys
import unicodedata
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

SIZES = {'iphone': (1320, 2868), 'ipad': (2064, 2752)}
BG_TOP, BG_BOTTOM = (0, 107, 94), (0, 77, 68)  # 앱 대표색(짙은 청록)
FONT = '/System/Library/Fonts/AppleSDGothicNeo.ttc'

CAPTIONS = {
    '01_거래': ('한 줄이면 기록 끝', '"커피 4,000원"처럼 적기만 하세요'),
    '02_달력': ('하루하루 한눈에', '달력으로 보는 우리 집 지출'),
    '03_통계': ('어디에 썼는지 저절로', '분류별 통계와 예산 알림'),
    '04_자산': ('통장·카드·현금을 한곳에', '총자산과 부채를 바로 확인'),
}


def font(size, bold):
    # AppleSDGothicNeo.ttc: 0=Regular … 6=Bold (index 는 macOS 버전에 따라 같다)
    return ImageFont.truetype(FONT, size, index=6 if bold else 0)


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
    s = W / 1320 if kind == 'iphone' else W / 1650
    tf, sf = font(round(96 * s), True), font(round(54 * s), False)
    top = round(150 * s)
    d.text((W / 2, top), title, font=tf, fill='white', anchor='mt')
    d.text((W / 2, top + round(140 * s)), sub, font=sf, fill=(220, 240, 236), anchor='mt')

    shot = Image.open(src).convert('RGB')
    area_top = top + round(290 * s)
    max_w, max_h = W * (0.80 if kind == 'iphone' else 0.84), H - area_top - round(40 * s)
    k = min(max_w / shot.width, max_h / shot.height)
    shot = shot.resize((round(shot.width * k), round(shot.height * k)), Image.LANCZOS)
    shot = rounded(shot, round((70 if kind == 'iphone' else 40) * s))
    x = (W - shot.width) // 2
    shadow = Image.new('RGBA', canvas.size, (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle([x, area_top + 20, x + shot.width, area_top + 20 + shot.height],
                                             round(70 * s), fill=(0, 0, 0, 110))
    canvas = Image.alpha_composite(canvas, shadow.filter(ImageFilter.GaussianBlur(30)))
    canvas.alpha_composite(shot, (x, area_top))
    return canvas.convert('RGB')


def main():
    src_dir, out_dir, kind = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
    out_dir.mkdir(parents=True, exist_ok=True)
    for src in sorted(src_dir.glob('*.png')):
        stem = unicodedata.normalize('NFC', src.stem)  # macOS 파일 이름은 한글이 풀어 쓴(NFD) 꼴이다
        if stem not in CAPTIONS:
            print('건너뜀(문구 없음):', src.name)
            continue
        img = compose(src, *CAPTIONS[stem], kind)
        assert img.size == SIZES[kind]
        img.save(out_dir / src.name)
        print('만듦:', out_dir / src.name, img.size)


if __name__ == '__main__':
    main()
