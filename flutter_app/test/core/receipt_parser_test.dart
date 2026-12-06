// Swift ReceiptParserTests.swift 를 옮긴 것. 두 구현이 같은 결과를 내야 한다.
import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/core/currency_code.dart';
import 'package:money_book/core/local_day.dart';
import 'package:money_book/core/receipt/receipt_parser.dart';

Decimal d(String s) => Decimal.parse(s);

final today = LocalDay.tryParseIso('2026-12-06')!;

void main() {
  group('ReceiptParser', () {
    test('koreanCardReceipt', () {
      final draft = ReceiptParser.parse([
        '[고객용]',
        '스타벅스 강남역점',
        '사업자번호: 123-45-67890 대표: 홍길동',
        'TEL: 02-123-4567',
        '2024-03-15 14:22:31',
        '아메리카노 2 9,000',
        '카페라떼 1 5,000',
        '합계 14,000',
        '부가세 1,273',
        '받을금액 14,000',
        '카드승인 14,000',
      ], today: today);
      expect(draft.day?.iso, '2024-03-15');
      expect(draft.amount, d('14000'));
      expect(draft.amountSource, ReceiptAmountSource.totalKeyword);
      expect(draft.currency, CurrencyCode.krw);
      expect(draft.merchant, '스타벅스 강남역점');
    });

    test('koreanPOSWithAmountOnNextLine', () {
      final draft = ReceiptParser.parse([
        '이마트 성수점',
        '영수증',
        '24/11/02 18:05',
        '우유 2,980',
        '결제금액',
        '52,300원',
        '받은금액 60,000',
        '거스름돈 7,700',
      ], today: today);
      expect(draft.day?.iso, '2024-11-02');
      expect(draft.amount, d('52300'));
      expect(draft.currency, CurrencyCode.krw);
      expect(draft.merchant, '이마트 성수점');
    });

    test('merchantLabel', () {
      final draft =
          ReceiptParser.parse(['신용카드 매출전표', '가맹점명: 김밥천국 성수점', '2026.12.01', '합계금액 8,000원'], today: today);
      expect(draft.merchant, '김밥천국 성수점');
      expect(draft.day?.iso, '2026-12-01');
      expect(draft.amount, d('8000'));
    });

    test('vietnameseReceipt', () {
      final draft = ReceiptParser.parse([
        'HÓA ĐƠN BÁN HÀNG',
        'Phở Thìn Bờ Hồ',
        'Đ/c: 13 Lò Đúc, Hà Nội',
        'Ngày: 05/12/2026 12:30',
        'Phở bò 2 x 50.000 100.000',
        'Trà đá 2 x 5.000 10.000',
        'Tổng cộng: 110.000đ',
        'Tiền khách đưa: 200.000',
        'Tiền thừa: 90.000',
      ], today: today);
      expect(draft.day?.iso, '2026-12-05');
      expect(draft.amount, d('110000'));
      expect(draft.currency, CurrencyCode.vnd);
      expect(draft.merchant, 'Phở Thìn Bờ Hồ');
    });

    test('vietnameseWithoutDiacritics', () {
      // OCR이 성조를 빠뜨려도 읽는다.
      final draft = ReceiptParser.parse(['Highlands Coffee', 'Ngay 01/12/2026', 'TONG CONG 65.000 VND'], today: today);
      expect(draft.amount, d('65000'));
      expect(draft.currency, CurrencyCode.vnd);
      expect(draft.day?.iso, '2026-12-01');
    });

    test('usReceipt', () {
      final draft = ReceiptParser.parse([
        "TRADER JOE'S",
        '123 MAIN ST',
        '12/05/2026 3:15 PM',
        'BANANA 0.99',
        'MILK 3.49',
        'SUBTOTAL 4.48',
        'TAX 0.27',
        r'TOTAL $4.75',
        r'CASH $10.00',
        r'CHANGE $5.25',
      ], today: today);
      expect(draft.day?.iso, '2026-12-05'); // 미국식 월/일
      expect(draft.amount, d('4.75'));
      expect(draft.currency, CurrencyCode.usd);
      expect(draft.merchant, "TRADER JOE'S");
    });

    test('fallsBackToLargestAmount', () {
      final draft = ReceiptParser.parse(['동네마트', '2024.05.01', '사과 3,000', '배 12,000원', '거스름돈 88,000'], today: today);
      expect(draft.amount, d('12000'));
      expect(draft.amountSource, ReceiptAmountSource.largestAmount);
    });

    test('ignoresFutureDatesAndPhoneNumbers', () {
      final draft =
          ReceiptParser.parse(['유효기간 2030-01-01', 'TEL 010-1234-5678', '2026-11-30', '합계 5,500'], today: today);
      expect(draft.day?.iso, '2026-11-30');
      expect(draft.amount, d('5500'));
    });

    test('nothingFound', () {
      final draft = ReceiptParser.parse(['감사합니다'], today: today);
      expect(draft.day, isNull);
      expect(draft.amount, isNull);
      expect(draft.merchant, isNull);
    });

    const tokenCases = [
      ('12,000', '12000'),
      ('110.000', '110000'),
      ('1,234.56', '1234.56'),
      ('4.75', '4.75'),
      ('1.234,5', '1234.5'),
    ];
    for (final (input, expected) in tokenCases) {
      test('tokens "$input"', () {
        final tokens = ReceiptParser.amountTokens('x $input y');
        expect(tokens.isEmpty ? null : tokens.first.value, d(expected));
      });
    }

    test('tokensSkipDatesTimesPhones', () {
      expect(ReceiptParser.amountTokens('2024-03-15 14:22 02-123-4567'), isEmpty);
    });
  });
}
