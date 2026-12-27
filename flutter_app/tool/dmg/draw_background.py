"""Mac 설치 창(DMG)의 배경을 그린다: 위의 앱을 아래 응용 프로그램 폴더로 끌어 넣으라는 화살표.

    python3 tool/dmg/draw_background.py     → tool/dmg/background.tiff (보통·레티나 화면용을 함께 담는다)

12개 언어로 쓰므로 글자는 넣지 않는다. 아이콘 자리는 settings.py 의 icon_locations 와 맞춘다.
"""
import subprocess
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw

W, H = 540, 540
PANEL = (110, 280, 430, 500)
OUT = Path(__file__).parent / 'background.tiff'


def draw(scale):
    k = scale * 4  # 크게 그린 뒤 줄여 가장자리를 매끄럽게
    im = Image.new('RGB', (W * k, H * k), 'white')
    d = ImageDraw.Draw(im)
    d.rounded_rectangle([v * k for v in PANEL], 10 * k, fill=(0xFB, 0xE6, 0xE9))
    x, top = W / 2, PANEL[1]
    d.rectangle([(x - 13) * k, (top - 1) * k, (x + 13) * k, (top + 22) * k], fill='white')
    d.polygon([((x - 29) * k, (top + 21) * k), ((x + 29) * k, (top + 21) * k), (x * k, (top + 48) * k)], fill='white')
    return im.resize((W * scale, H * scale), Image.LANCZOS)


with tempfile.TemporaryDirectory() as tmp:
    files = []
    for scale in (1, 2):
        path = f'{tmp}/bg{scale}.png'
        draw(scale).save(path, dpi=(72 * scale, 72 * scale))
        files.append(path)
    subprocess.run(['tiffutil', '-cathidpicheck', *files, '-out', str(OUT)], check=True, capture_output=True)
print(OUT)
