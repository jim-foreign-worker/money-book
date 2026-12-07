import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/core/ledger/card_billing.dart';
import 'package:money_book/core/local_day.dart';

void main() {
  LocalDay d(int y, int m, int day) => LocalDay.of(y, m, day)!;

  test('결제일 14일·마감 말일: 지난달 한 달 사용분을 이번 달 14일에 낸다', () {
    const b = CardBilling(payDay: 14, closeDay: 31);
    expect(b.statementFor(const YearMonth(2026, 12)), CardStatement(from: d(2026, 11, 1), to: d(2026, 11, 30), payDate: d(2026, 12, 14)));
    // 2월 사용분(말일 28일)은 3월 14일.
    expect(b.statementFor(const YearMonth(2027, 3)), CardStatement(from: d(2027, 2, 1), to: d(2027, 2, 28), payDate: d(2027, 3, 14)));
  });

  test('결제일 25일·마감 11일: 지난달 12일~이번 달 11일 사용분을 이번 달 25일에 낸다', () {
    const b = CardBilling(payDay: 25, closeDay: 11);
    expect(b.statementFor(const YearMonth(2026, 12)), CardStatement(from: d(2026, 11, 12), to: d(2026, 12, 11), payDate: d(2026, 12, 25)));
  });

  test('그달에 없는 날은 말일로 본다', () {
    const b = CardBilling(payDay: 31, closeDay: 30);
    final feb = b.statementFor(const YearMonth(2027, 2));
    // 마감 30일 ≥ 결제 31일? 아니다(30 < 31) → 같은 달에 낸다. 2월은 둘 다 28일.
    expect(feb, CardStatement(from: d(2027, 1, 31), to: d(2027, 2, 28), payDate: d(2027, 2, 28)));
    expect(b.statementFor(const YearMonth(2027, 3)).from, d(2027, 3, 1));
  });

  test('다음 결제: 결제일 당일은 그날, 지나면 다음 달', () {
    const b = CardBilling(payDay: 14, closeDay: 31);
    expect(b.nextStatement(d(2026, 12, 14)).payDate, d(2026, 12, 14));
    expect(b.nextStatement(d(2026, 12, 15)).payDate, d(2027, 1, 14));
    expect(b.nextStatement(d(2026, 12, 1)).payDate, d(2026, 12, 14));
  });

  test('밀린 결제일: 기준일 다음부터 오늘까지', () {
    const b = CardBilling(payDay: 14, closeDay: 31);
    final due = b.statementsDue(after: d(2026, 10, 14), through: d(2027, 1, 14)).map((s) => s.payDate).toList();
    expect(due, [d(2026, 11, 14), d(2026, 12, 14), d(2027, 1, 14)]);
    expect(b.statementsDue(after: d(2027, 1, 14), through: d(2027, 1, 20)), isEmpty);
  });
}
