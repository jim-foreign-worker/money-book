"""머니북 앱 아이콘: 책 표지 위의 돼지 저금통 픽토그램, 가운데 Money 의 M.

    python3 tool/app_icon/draw.py tool/app_icon   (Pillow 필요)
    dart run flutter_launcher_icons              (pubspec.yaml 설정으로 플랫폼별 아이콘 생성)
"""
import sys
from PIL import Image, ImageDraw, ImageFilter, ImageFont

S = 4
N = 1024 * S
OUT = sys.argv[1]
FONT = '/System/Library/Fonts/Supplemental/Arial Rounded Bold.ttf'

BG_TOP = (0xCE, 0x11, 0x30)   # NSTAGE 레드 #CE1130
BG_BOT = (0xA9, 0x0E, 0x27)   # NSTAGE 레드 700 #A90E27
PIG = (0xCE, 0x11, 0x30)
WHITE = (255, 255, 255)
SPINE = (0xF6, 0xC9, 0xD0)      # 레드 워시(#FCECEE)보다 한 단계 진하게
PAGES = (236, 239, 241)
PAGE_LINE = (207, 216, 220)

def gradient(size, top, bot):
    g = Image.new('RGB', (1, 256))
    for y in range(256):
        t = y / 255
        g.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(top, bot)))
    return g.resize(size, Image.BICUBIC)

def p(*xy):
    return [v * S for v in xy]

def symbol(dx=0, dy=0):
    img = Image.new('RGBA', (N, N), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    # 책: 페이지 묶음(오른쪽·아래로 보이는 종이) → 표지 → 책등
    L, T, R, B = 222 + dx, 190 + dy, 802 + dx, 810 + dy
    d.rounded_rectangle(p(L + 30, T + 26, R + 22, B + 26), 34 * S, fill=PAGES)
    for i in range(3):
        y = B + 6 + i * 7
        d.line(p(L + 60, y, R + 4, y), fill=PAGE_LINE, width=3 * S)
    d.rounded_rectangle(p(L, T, R, B), 40 * S, fill=WHITE)
    d.rounded_rectangle(p(L, T, L + 70, B), 40 * S, fill=SPINE)
    d.rectangle(p(L + 40, T, L + 70, B), fill=SPINE)
    # 돼지 픽토그램(오른쪽을 보는 저금통)
    cx, cy = 535 + dx, 520 + dy
    d.ellipse(p(cx - 165, cy - 120, cx + 135, cy + 120), fill=PIG)                     # 몸통
    import math                                                                          # 귀: 비스듬한 타원
    ex, ey, erx, ery, ang = cx + 72, cy - 112, 26, 48, math.radians(28)
    d.polygon([v * S for t in range(72)
               for v in (ex + erx * math.cos(t / 36 * math.pi) * math.cos(ang) - ery * math.sin(t / 36 * math.pi) * math.sin(ang),
                         ey + erx * math.cos(t / 36 * math.pi) * math.sin(ang) + ery * math.sin(t / 36 * math.pi) * math.cos(ang))],
              fill=PIG)
    d.rounded_rectangle(p(cx + 105, cy - 40, cx + 185, cy + 35), 26 * S, fill=PIG)    # 코
    for ny in (-12, 12):
        d.ellipse(p(cx + 155 - 9, cy + ny - 9 - 2, cx + 155 + 9, cy + ny + 9 - 2), fill=WHITE)  # 콧구멍
    d.ellipse(p(cx + 70 - 11, cy - 55 - 11, cx + 70 + 11, cy - 55 + 11), fill=WHITE)  # 눈
    for lx in (cx - 115, cx + 35):
        d.rounded_rectangle(p(lx, cy + 85, lx + 55, cy + 175), 18 * S, fill=PIG)       # 다리
    d.ellipse(p(cx - 212, cy - 42, cx - 152, cy + 18), outline=PIG, width=16 * S)       # 꼬리(말린 고리)
    d.rounded_rectangle(p(cx - 70, cy - 112, cx + 10, cy - 98), 7 * S, fill=WHITE)    # 동전 넣는 곳
    # 가운데 Money 의 M
    font = ImageFont.truetype(FONT, 170 * S)
    mx = cx - 15
    d.text((mx * S, (cy + 8) * S), 'M', font=font, fill=WHITE, anchor='mm')
    return img

def shadow(sym, offset=14, blur=18, alpha=70):
    a = sym.split()[3].point(lambda v: v * alpha // 255)
    sh = Image.new('RGBA', sym.size, (70, 0, 12, 0))
    sh.putalpha(a)
    sh = sh.filter(ImageFilter.GaussianBlur(blur * S))
    out = Image.new('RGBA', sym.size, (0, 0, 0, 0))
    out.alpha_composite(sh, (0, offset * S))
    out.alpha_composite(sym)
    return out

def scaled(sym, k):
    small = sym.resize((round(N * k), round(N * k)), Image.LANCZOS)
    out = Image.new('RGBA', (N, N), (0, 0, 0, 0))
    o = (N - small.width) // 2
    out.alpha_composite(small, (o, o))
    return out

def save(img, name):
    img.resize((1024, 1024), Image.LANCZOS).save(f'{OUT}/{name}.png')

sym = shadow(symbol(dx=-12, dy=-14))
full = gradient((N, N), BG_TOP, BG_BOT).convert('RGBA')
full.alpha_composite(scaled(sym, 0.98))
save(full.convert('RGB'), 'icon_full')            # iOS·Android(기존)·Windows: 모서리는 OS가 깎는다
save(scaled(sym, 1.06), 'icon_fg')                # Android 적응형 아이콘 전경. 플러그인이 16% 여백을 더해 실제로는 72%
save(gradient((N, N), BG_TOP, BG_BOT), 'icon_bg')          # Android 적응형 아이콘 배경                # Android 적응형 아이콘 전경(안전 영역 66% 안)
mac = Image.new('RGBA', (N, N), (0, 0, 0, 0))     # macOS: 여백 있는 둥근 사각형
m, rad = 100 * S, 185 * S
mask = Image.new('L', (N, N), 0)
ImageDraw.Draw(mask).rounded_rectangle((m, m, N - m, N - m), rad, fill=255)
sh = mask.filter(ImageFilter.GaussianBlur(14 * S)).point(lambda v: v * 90 // 255)
shimg = Image.new('RGBA', (N, N), (0, 0, 0, 0)); shimg.putalpha(sh)
mac.alpha_composite(shimg, (0, 10 * S))
bg = gradient((N, N), BG_TOP, BG_BOT).convert('RGBA'); bg.putalpha(mask)
mac.alpha_composite(bg)
mac.alpha_composite(scaled(sym, 0.90))
save(mac, 'icon_mac')

print('ok')
