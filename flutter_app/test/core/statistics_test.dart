// Swift StatisticsTests.swift 를 옮긴 것.
import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/core/currency_code.dart';
import 'package:money_book/core/ledger/statistics.dart';
import 'package:money_book/core/local_day.dart';
import 'package:money_book/core/rates/exchange_rate_table.dart';
import 'package:money_book/core/records.dart';

LocalDay day(String iso) => LocalDay.tryParseIso(iso)!;
Decimal dec(String s) => Decimal.parse(s);
Decimal n(int v) => Decimal.fromInt(v);

const krw = CurrencyCode.krw, usd = CurrencyCode.usd;

final krwAccount = AccountRecord(id: 'krw-account', name: '월급통장', currency: krw, openingBalance: n(1000000));
final usdAccount = AccountRecord(id: 'usd-account', name: '달러 통장', currency: usd, openingBalance: n(100));

/// USD→KRW 직접 환율: 1월 2일 1300, 1월 3일 1350.
ExchangeRateTable get rates => ExchangeRateTable(rates: [
      ExchangeRate(day: day('2024-01-02'), base: usd, quote: krw, rate: n(1300)),
      ExchangeRate(day: day('2024-01-03'), base: usd, quote: krw, rate: n(1350)),
    ]);

List<TransactionRecord> get records => [
      TransactionRecord(id: '1', day: day('2024-01-02'), kind: TransactionKind.expense, amount: n(10), currency: usd,
          accountId: usdAccount.id, categoryName: '식비'),
      TransactionRecord(id: '2', day: day('2024-01-03'), kind: TransactionKind.expense, amount: n(10), currency: usd,
          accountId: usdAccount.id, categoryName: '식비'),
      TransactionRecord(id: '3', day: day('2024-01-03'), kind: TransactionKind.expense, amount: n(5000), currency: krw,
          accountId: krwAccount.id, categoryName: '교통'),
      TransactionRecord(id: '4', day: day('2024-01-04'), kind: TransactionKind.income, amount: n(3000000), currency: krw,
          accountId: krwAccount.id, categoryName: '급여'),
      // 이체는 통계에서 빠진다.
      TransactionRecord(id: '5', day: day('2024-01-04'), kind: TransactionKind.transfer, amount: n(135000), currency: krw,
          accountId: krwAccount.id, counterAccountId: usdAccount.id, incomingAmount: n(100)),
    ];

final january = DayRange.month(const YearMonth(2024, 1));

void main() {
  test('eachTransactionUsesItsOwnDayRate', () {
    final summary = StatisticsCalculator(baseCurrency: krw, rates: rates).summarize(records, january);
    // 10 USD × 1300 + 10 USD × 1350 + 5,000 = 31,500
    expect(summary.expense, n(31500));
    expect(summary.income, n(3000000));
    expect(summary.net, n(2968500));
    expect(summary.missingRates, isEmpty);
    expect(summary.transactionCount, 4);
  });

  test('categoryBreakdown', () {
    final summary = StatisticsCalculator(baseCurrency: krw, rates: rates).summarize(records, january);
    final food = summary.categories.firstWhere((c) => c.name == '식비');
    expect(food.amount, n(26500));
    expect((food.share - 26500.0 / 31500.0).abs() < 0.000001, isTrue);
    expect(summary.categories.first.name, '식비'); // 지출 큰 순
  });

  test('otherBaseCurrency', () {
    final summary = StatisticsCalculator(baseCurrency: usd, rates: rates)
        .summarize(records, DayRange(day('2024-01-03'), day('2024-01-03')));
    // 10 USD + 5,000 KRW / 1350
    expect(summary.expense.round(scale: 20), (n(10) + decimalDivide(n(5000), dec('1350'))).round(scale: 20));
  });

  test('missingRateIsReportedNotGuessed', () {
    final summary = StatisticsCalculator(baseCurrency: krw, rates: ExchangeRateTable()).summarize(records, january);
    expect(summary.expense, n(5000));
    expect(summary.missingRates, [
      MissingRate(currency: usd, day: day('2024-01-02')),
      MissingRate(currency: usd, day: day('2024-01-03')),
    ]);
  });

  test('trend', () {
    final trend = StatisticsCalculator(baseCurrency: krw, rates: rates)
        .trend(records, [const YearMonth(2023, 12), const YearMonth(2024, 1)]);
    expect(trend.map((t) => t.expense), [Decimal.zero, n(31500)]);
  });

  test('balancesInAccountCurrency', () {
    final balances = BalanceCalculator.balances(accounts: [krwAccount, usdAccount], transactions: records);
    expect(balances[krwAccount.id], n(1000000 - 5000 + 3000000 - 135000));
    expect(balances[usdAccount.id], n(100 - 20 + 100));
  });

  test('netWorthUsesTodayRate', () {
    final accounts = [krwAccount, usdAccount];
    final balances = BalanceCalculator.balances(accounts: accounts, transactions: records);
    final worth = BalanceCalculator.netWorth(
        balances: balances, accounts: accounts, baseCurrency: krw, rates: rates, on: day('2024-01-05'));
    expect(worth.total, n(3860000 + 180 * 1350));
    expect(worth.missingCurrencies, isEmpty);
  });
}
