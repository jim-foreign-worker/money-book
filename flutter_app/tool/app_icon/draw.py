"""머니북 앱 아이콘: 책 표지 위의 돼지 저금통(동전이 들어가는 중), 가운데 Money 의 M.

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
GOLD = (0xF5, 0xB7, 0x2A)
GOLD_DARK = (0xD9, 0x96, 0x0F)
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
    # 돼지 저금통(오른쪽을 본다): 통통한 몸통, 짧고 굵은 다리, 앞으로 나온 코, 작은 삼각 귀, 말린 꼬리, 등의 동전 구멍
    cx, cy = 538 + dx, 505 + dy
    d.ellipse(p(cx - 190, cy - 135, cx + 175, cy + 135), fill=PIG)                     # 몸통
    d.ellipse(p(cx - 200, cy - 100, cx - 40, cy + 120), fill=PIG)                      # 엉덩이를 조금 더 둥글게
    d.rounded_rectangle(p(cx + 140, cy - 40, cx + 205, cy + 36), 22 * S, fill=PIG)    # 코(원통)
    d.ellipse(p(cx + 188, cy - 40, cx + 224, cy + 36), fill=PIG)                       # 코 끝면
    for ny in (-14, 12):
        d.ellipse(p(cx + 200, cy + ny - 9, cx + 214, cy + ny + 9), fill=WHITE)         # 콧구멍
    # 귀: 둥근 모서리 삼각형(따로 그려 흐림→문턱으로 모서리를 굴린다)
    ear = Image.new('L', (N, N), 0)
    ImageDraw.Draw(ear).polygon(p(cx + 20, cy - 100, cx + 125, cy - 96, cx + 102, cy - 178), fill=255)
    ear = ear.filter(ImageFilter.GaussianBlur(12 * S)).point(lambda v: 255 if v > 110 else 0)
    img.paste(Image.new('RGBA', (N, N), PIG + (255,)), (0, 0), ear)
    d.ellipse(p(cx + 92, cy - 62, cx + 116, cy - 38), fill=WHITE)                      # 눈
    for lx in (cx - 140, cx + 55):
        d.rounded_rectangle(p(lx, cy + 80, lx + 72, cy + 182), 22 * S, fill=PIG)       # 다리(짧고 굵게)
    d.arc(p(cx - 246, cy - 66, cx - 194, cy - 14), 340, 250, fill=PIG, width=14 * S)   # 꼬리(돼지 꼬리처럼 말림)
    d.line(p(cx - 199, cy - 34, cx - 178, cy - 30), fill=PIG, width=14 * S)
    d.rounded_rectangle(p(cx - 60, cy - 128, cx + 30, cy - 110), 9 * S, fill=WHITE)   # 동전 넣는 곳
    # 동전(구멍에 반쯤 들어가는 중)
    d.ellipse(p(cx - 42, cy - 200, cx + 12, cy - 146), fill=GOLD)
    d.ellipse(p(cx - 30, cy - 188, cx, cy - 158), outline=GOLD_DARK, width=5 * S)
    # 가운데 Money 의 M
    font = ImageFont.truetype(FONT, 170 * S)
    mx = cx - 10
    d.text((mx * S, (cy + 12) * S), 'M', font=font, fill=WHITE, anchor='mm')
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

# Microsoft Store 상자 그림(1:1, 2160×2160). 앱 아이콘과 같은 그림을 큰 크기로 — 스토어 목록·검색에 쓰인다.
import os
os.makedirs(f'{OUT}/../../../store_assets/final/windows', exist_ok=True)
full.convert('RGB').resize((2160, 2160), Image.LANCZOS).save(f'{OUT}/../../../store_assets/final/windows/box_art_2160.png')

print('ok')
