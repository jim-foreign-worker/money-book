"""홈페이지에서 바로 받는 Mac 설치 파일을 website/public/download/MoneyBook.dmg 로 가져온다.

    python3 website/fetch_mac_dmg.py      (GitHub Actions 가 build.py 뒤에 돌린다)

업데이트 목록(src/mac/appcast.xml)의 가장 새 버전을 공개 저장소 money-book-site 의 Releases 에서 받는다. 그래서 홈페이지에서 받는 버전과
자동 업데이트 버전이 늘 같다. 크기가 목록과 다르면 멈춰서 홈페이지를 배포하지 않는다.
설치 파일은 저장소에 넣지 않는다(public/ 은 gitignore).
"""
import urllib.request
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).parent
SPARKLE = '{http://www.andymatuschak.org/xml-namespaces/sparkle}'
PREFIX = 'https://github.com/jim-foreign-worker/money-book-site/releases/download/'


def main():
    # 앱 저장소에서는 src/ 를, 공개 저장소(money-book-site)에서는 완성된 public/ 을 읽는다
    feed = ROOT / 'src' / 'mac' / 'appcast.xml'
    if not feed.exists():
        feed = ROOT / 'public' / 'mac' / 'appcast.xml'
    items = ET.parse(feed).getroot().iter('item')
    newest = max(items, key=lambda i: int(i.findtext(f'{SPARKLE}version')))
    file = newest.find('enclosure')
    url, length = file.get('url'), int(file.get('length'))
    if not url.startswith(PREFIX):
        raise SystemExit(f'설치 파일 주소가 이상하다: {url}')
    with urllib.request.urlopen(url, timeout=120) as response:
        data = response.read()
    if len(data) != length:
        raise SystemExit(f'설치 파일 크기가 업데이트 목록과 다르다: {len(data)} != {length}')
    target = ROOT / 'public' / 'download' / 'MoneyBook.dmg'
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(data)
    print(f'{newest.findtext("title")} → {target} ({length:,}바이트)')


if __name__ == '__main__':
    main()
