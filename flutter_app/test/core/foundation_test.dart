// Swift FoundationTests.swift 를 옮긴 것. 두 구현이 같은 결과를 내야 한다.
import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/core/currency_code.dart';
import 'package:money_book/core/decimal_text.dart';
import 'package:money_book/core/local_day.dart';
import 'package:money_book/core/money.dart';

Decimal d(String s) => Decimal.parse(s);

void main() {
  group('LocalDay', () {
    test('iso 왕복', () {
      expect(LocalDay.tryParseIso('2024-02-29')!.iso, '2024-02-29');
      expect(LocalDay.tryParseIso('2023-02-29'), isNull);
      expect(LocalDay.tryParseIso('2024-13-01'), isNull);
    });

    test('날짜 계산', () {
      final day = LocalDay.tryParseIso('2024-12-31')!;
      expect(day.addingDays(1).iso, '2025-01-01');
      expect(LocalDay.fromDayNumber(day.dayNumber), day);
      expect(LocalDay.tryParseIso('1970-01-01')!.dayNumber, 0);
      expect(LocalDay.tryParseIso('1969-12-31')!.dayNumber, -1);
    });

    test('시간대별 날짜', () {
      // 2024-01-01 15:30 UTC = 하노이 22:30 = 서울 다음 날 00:30
      final instant = DateTime.fromMillisecondsSinceEpoch(1704123000 * 1000, isUtc: true);
      expect(LocalDay.fromDateTime(instant.add(const Duration(hours: 9))).iso, '2024-01-02');
      expect(LocalDay.fromDateTime(instant.add(const Duration(hours: 7))).iso, '2024-01-01');
    });

    test('YearMonth', () {
      expect(const YearMonth(2024, 2).lastDay.iso, '2024-02-29');
      expect(const YearMonth(2024, 12).next, const YearMonth(2025, 1));
      expect(const YearMonth(2024, 1).previous, const YearMonth(2023, 12));
      expect(const YearMonth(2024, 2).days.length, 29);
    });
  });

  group('CurrencyCode', () {
    test('해석', () {
      expect(CurrencyCode.tryParse(' usd ')?.code, 'USD');
      expect(CurrencyCode.tryParse('US'), isNull);
      expect(CurrencyCode.tryParse('12A'), isNull);
    });

    test('소수 자리수', () {
      expect(CurrencyCode.krw.minorUnits, 0);
      expect(CurrencyCode.vnd.minorUnits, 0);
      expect(CurrencyCode.usd.minorUnits, 2);
      expect(CurrencyCode.tryParse('KWD')!.minorUnits, 3);
    });

    test('표시 반올림', () {
      expect(Money(d('1234.5'), CurrencyCode.krw).roundedForDisplay, d('1235'));
      expect(Money(d('1.005'), CurrencyCode.usd).roundedForDisplay, d('1.01'));
    });
  });

  group('DecimalText', () {
    test('저장 형식', () {
      expect(DecimalText.decode('12345.67'), d('12345.67'));
      expect(DecimalText.decode('12abc'), isNull);
      expect(DecimalText.decode('1,000'), isNull);
      expect(DecimalText.encode(d('0.1') + d('0.2')), '0.3');
    });

    const amounts = {
      '12,000': '12000', '₩12,000': '12000', '12,000원': '12000', r'$1.50': '1.5',
      '1,000 KRW': '1000', '(1,000)': '-1000', '−500': '-500', '-1,234.5': '-1234.5',
      '1.234.567': '1234567', '1.234.567 ₫': '1234567', '1.234,56': '1234.56',
      '12,5': '12.5', '+300': '300', '0.05': '0.05',
    };
    for (final e in amounts.entries) {
      test('금액 "${e.key}"', () => expect(DecimalText.parseAmount(e.key), d(e.value)));
    }
    for (final bad in ['', 'abc', '1,2,3', '1.2.3', '--5']) {
      test('잘못된 금액 "$bad"', () => expect(DecimalText.parseAmount(bad), isNull));
    }
  });
}
