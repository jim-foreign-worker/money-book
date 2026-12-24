"""홈페이지·스토어 스크린샷용 예시 가계부(한국어·영어·베트남어·인도네시아어·스페인어·일본어·튀르키예어·프랑스어).

    python3 tool/demo_data/make_demo.py tool/demo_data/out

언어마다 demo_<lang>.csv 와 demo_<lang>.accounts.json 을 만든다. 앱은 디버그 빌드에서
--dart-define=MB_DEMO_DATA=<기기 안 경로> 를 주면 처음 켤 때 이 파일을 가져온다(lib/app/demo_seed.dart).
분류 이름은 앱이 첫 실행 때 만드는 기본 분류의 번역과 같아야 한다(assets/i18n/strings.json).
"""
import csv
import datetime as dt
import json
import random
import sys
from pathlib import Path

OUT = Path(sys.argv[1])
OUT.mkdir(parents=True, exist_ok=True)
STRINGS = json.loads((Path(__file__).parents[2] / 'assets' / 'i18n' / 'strings.json').read_text(encoding='utf-8'))
START, END = dt.date(2026, 11, 1), dt.date(2026, 12, 6)


def cat(ko, lang):
    return ko if lang == 'ko' else STRINGS[ko][lang]


ACCOUNTS = {  # 키: (종류, 시작 잔액 KRW)
    'cash': ('cash', 150000), 'bank': ('bank', 2400000), 'card': ('creditCard', 0),
    'kid': ('cash', 30000), 'save': ('savings', 8000000),
}
ACCOUNT_NAMES = {
    'ko': {'cash': '현금', 'bank': '생활비 통장', 'card': '신용카드', 'kid': '아이 용돈', 'save': '비상금 저축'},
    'en': {'cash': 'Cash', 'bank': 'Checking', 'card': 'Credit Card', 'kid': "Kid's Allowance", 'save': 'Emergency Savings'},
    'vi': {'cash': 'Tiền mặt', 'bank': 'Tài khoản chi tiêu', 'card': 'Thẻ tín dụng', 'kid': 'Tiền tiêu vặt của con', 'save': 'Tiết kiệm'},
    'id': {'cash': 'Tunai', 'bank': 'Rekening harian', 'card': 'Kartu kredit', 'kid': 'Uang saku anak', 'save': 'Dana darurat'},
    'es': {'cash': 'Efectivo', 'bank': 'Cuenta corriente', 'card': 'Tarjeta de crédito', 'kid': 'Paga de los niños', 'save': 'Ahorros'},
    'ja': {'cash': '現金', 'bank': '生活費口座', 'card': 'クレジットカード', 'kid': '子どものお小遣い', 'save': '貯金'},
    'tr': {'cash': 'Nakit', 'bank': 'Vadesiz hesap', 'card': 'Kredi kartı', 'kid': 'Çocuk harçlığı', 'save': 'Birikim'},
    'fr': {'cash': 'Espèces', 'bank': 'Compte courant', 'card': 'Carte de crédit', 'kid': 'Argent de poche des enfants', 'save': 'Épargne'},
}
CURRENCY = {'ko': 'KRW', 'en': 'USD', 'vi': 'VND', 'id': 'IDR', 'es': 'EUR', 'ja': 'JPY', 'tr': 'TRY', 'fr': 'EUR'}

# (분류, 계좌, 원화 금액 범위, {언어: 내용})
DAILY = [
    ('식비', 'card', (38000, 96000), {'ko': '마트 장보기', 'en': 'Groceries', 'vi': 'Đi chợ', 'id': 'Belanja dapur', 'es': 'Compra del súper', 'ja': 'スーパーで買い物', 'tr': 'Market alışverişi', 'fr': 'Supermarché'}),
    ('식비', 'card', (7000, 12000), {'ko': '점심 김밥', 'en': 'Lunch', 'vi': 'Cơm trưa', 'id': 'Makan siang', 'es': 'Almuerzo', 'ja': 'ランチ', 'tr': 'Öğle yemeği', 'fr': 'Déjeuner'}),
    ('식비', 'cash', (5000, 9000), {'ko': '동네 빵집', 'en': 'Bakery', 'vi': 'Tiệm bánh', 'id': 'Toko roti', 'es': 'Panadería', 'ja': 'パン屋', 'tr': 'Fırın', 'fr': 'Boulangerie'}),
    ('식비', 'card', (21000, 28000), {'ko': '치킨 배달', 'en': 'Takeout dinner', 'vi': 'Gà rán giao tận nơi', 'id': 'Pesan antar makan malam', 'es': 'Cena a domicilio', 'ja': 'デリバリー', 'tr': 'Akşam yemeği siparişi', 'fr': 'Dîner livré'}),
    ('간식비', 'card', (4500, 6500), {'ko': '카페 라떼', 'en': 'Coffee', 'vi': 'Cà phê sữa', 'id': 'Kopi susu', 'es': 'Café con leche', 'ja': 'カフェラテ', 'tr': 'Kahve', 'fr': 'Café crème'}),
    ('간식비', 'kid', (1500, 4000), {'ko': '편의점 간식', 'en': 'Snacks', 'vi': 'Ăn vặt', 'id': 'Jajan', 'es': 'Merienda', 'ja': 'コンビニのおやつ', 'tr': 'Atıştırmalık', 'fr': 'Goûter'}),
    ('교통/차량', 'card', (1500, 2900), {'ko': '지하철', 'en': 'Subway', 'vi': 'Grab', 'id': 'KRL', 'es': 'Metro', 'ja': '電車', 'tr': 'Metro', 'fr': 'Métro'}),
    ('교통/차량', 'card', (55000, 72000), {'ko': '주유', 'en': 'Gas', 'vi': 'Đổ xăng', 'id': 'Isi bensin', 'es': 'Gasolina', 'ja': 'ガソリン', 'tr': 'Benzin', 'fr': 'Essence'}),
    ('생활용품', 'card', (8000, 32000), {'ko': '생활용품점', 'en': 'Household supplies', 'vi': 'Đồ dùng gia đình', 'id': 'Kebutuhan rumah', 'es': 'Artículos del hogar', 'ja': '日用品', 'tr': 'Ev ihtiyaçları', 'fr': 'Produits ménagers'}),
    ('문화생활', 'card', (18000, 45000), {'ko': '키즈카페', 'en': "Kids' play café", 'vi': 'Khu vui chơi trẻ em', 'id': 'Taman bermain anak', 'es': 'Parque infantil', 'ja': 'キッズパーク', 'tr': 'Çocuk oyun parkı', 'fr': 'Parc de jeux'}),
    ('문화생활', 'card', (26000, 34000), {'ko': '가족 영화', 'en': 'Family movie', 'vi': 'Xem phim cả nhà', 'id': 'Nonton bareng keluarga', 'es': 'Cine en familia', 'ja': '家族で映画', 'tr': 'Ailece sinema', 'fr': 'Cinéma en famille'}),
    ('건강', 'card', (6000, 18000), {'ko': '소아과·약국', 'en': 'Pediatrician', 'vi': 'Phòng khám nhi', 'id': 'Dokter anak', 'es': 'Pediatra', 'ja': '小児科・薬局', 'tr': 'Çocuk doktoru', 'fr': 'Pédiatre'}),
    ('교육', 'kid', (3000, 12000), {'ko': '문제집', 'en': 'Workbook', 'vi': 'Sách bài tập', 'id': 'Buku latihan', 'es': 'Cuaderno de ejercicios', 'ja': 'ドリル', 'tr': 'Çalışma kitabı', 'fr': "Cahier d'exercices"}),
]
WEIGHTS = [6, 5, 4, 2, 6, 5, 6, 1, 3, 1, 1, 1, 2]
# (날짜, 분류, 계좌, 금액, 구분, {언어: 내용})
MONTHLY = [
    (1, '용돈', 'kid', 50000, 'income', {'ko': '이번 달 용돈', 'en': 'Monthly allowance', 'vi': 'Tiền tiêu vặt tháng này', 'id': 'Uang saku bulan ini', 'es': 'Paga del mes', 'ja': '今月のお小遣い', 'tr': 'Bu ayın harçlığı', 'fr': 'Argent de poche du mois'}),
    (5, '교육', 'bank', 150000, 'expense', {'ko': '피아노 학원', 'en': 'Piano lessons', 'vi': 'Học đàn piano', 'id': 'Les piano', 'es': 'Clases de piano', 'ja': 'ピアノ教室', 'tr': 'Piyano dersi', 'fr': 'Cours de piano'}),
    (20, '주거/통신', 'bank', 89000, 'expense', {'ko': '휴대폰 요금', 'en': 'Phone bill', 'vi': 'Cước điện thoại', 'id': 'Tagihan HP', 'es': 'Factura del móvil', 'ja': '携帯料金', 'tr': 'Telefon faturası', 'fr': 'Forfait mobile'}),
    (25, '월급', 'bank', 3800000, 'income', {'ko': '월급', 'en': 'Salary', 'vi': 'Lương', 'id': 'Gaji', 'es': 'Nómina', 'ja': '給料', 'tr': 'Maaş', 'fr': 'Salaire'}),
    (25, '주거/통신', 'bank', 230000, 'expense', {'ko': '관리비', 'en': 'Utilities', 'vi': 'Phí quản lý', 'id': 'Iuran bulanan', 'es': 'Gastos de comunidad', 'ja': '管理費', 'tr': 'Aidat', 'fr': 'Charges'}),
]


def convert(krw, lang):
    if lang == 'ko':
        return f'{round(krw, -2):.0f}'
    if lang == 'en':
        return f'{krw / 1000:.2f}'
    if lang == 'es':
        return f'{round(krw / 1500, -1):.0f}' if krw >= 50000 else f'{krw / 1500:.2f}'
    if lang == 'id':
        return f'{round(krw * 12, -2):.0f}'
    if lang == 'ja':
        return f'{round(krw / 9.3, -1):.0f}'
    if lang == 'tr':
        return f'{round(krw / 33, -1):.0f}' if krw >= 50000 else f'{krw / 33:.2f}'
    if lang == 'fr':
        return convert(krw, 'es')
    return f'{round(krw * 18, -3):.0f}'


for lang in ('ko', 'en', 'vi', 'id', 'es', 'ja', 'tr', 'fr'):
    rng = random.Random(417)
    names = ACCOUNT_NAMES[lang]
    rows = []
    day = START
    while day <= END:
        for d, category, account, krw, kind, text in MONTHLY:
            if day.day == d:
                rows.append((day, kind, krw, account, category, text[lang]))
        for _ in range(rng.choice([1, 2, 2, 3, 3, 4])):
            category, account, (lo, hi), text = rng.choices(DAILY, WEIGHTS)[0]
            rows.append((day, 'expense', rng.randint(lo, hi), account, category, text[lang]))
        day += dt.timedelta(days=1)
    with open(OUT / f'demo_{lang}.csv', 'w', newline='', encoding='utf-8') as f:
        w = csv.writer(f)
        w.writerow(['날짜', '구분', '금액', '통화', '계좌', '대분류', '내용(가맹점)'])
        for day, kind, krw, account, category, text in rows:
            w.writerow([day.isoformat(), kind, convert(krw, lang), CURRENCY[lang], names[account], cat(category, lang), text])
    accounts = [{'name': names[k], 'kind': kind, 'opening': convert(opening, lang)} for k, (kind, opening) in ACCOUNTS.items()]
    for account in accounts:
        if account['kind'] == 'creditCard':
            account.update(payment=names['bank'], payDay=14, closeDay=31)
    (OUT / f'demo_{lang}.accounts.json').write_text(json.dumps(accounts, ensure_ascii=False, indent=1), encoding='utf-8')
    print(lang, len(rows), 'rows')
