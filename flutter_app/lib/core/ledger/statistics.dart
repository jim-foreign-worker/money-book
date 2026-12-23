import 'package:decimal/decimal.dart';

import '../currency_code.dart';
import '../local_day.dart';
import '../money.dart';
import '../rates/exchange_rate_table.dart';
import '../records.dart';

/// 환율이 없어 환산하지 못한 경우.
class MissingRate implements Comparable<MissingRate> {
  const MissingRate({required this.currency, required this.day});

  final CurrencyCode currency;
  final LocalDay day;

  @override
  int compareTo(MissingRate other) {
    final byDay = day.compareTo(other.day);
    return byDay != 0 ? byDay : currency.compareTo(other.currency);
  }

  @override
  bool operator ==(Object other) => other is MissingRate && other.currency == currency && other.day == day;

  @override
  int get hashCode => Object.hash(currency, day);

  @override
  String toString() => 'MissingRate($currency, $day)';
}

class CategoryTotal {
  const CategoryTotal({required this.kind, required this.name, required this.amount, required this.share});

  String get id => '${kind.name}|$name';
  final TransactionKind kind;
  final String name;
  final Decimal amount;

  /// 같은 구분(수입/지출) 합계 대비 비율, 0...1.
  final double share;

  @override
  bool operator ==(Object other) =>
      other is CategoryTotal && other.kind == kind && other.name == name && other.amount == amount && other.share == share;

  @override
  int get hashCode => Object.hash(kind, name, amount, share);
}

class PeriodSummary {
  const PeriodSummary({
    required this.baseCurrency,
    required this.income,
    required this.expense,
    required this.categories,
    required this.missingRates,
    required this.transactionCount,
  });

  final CurrencyCode baseCurrency;
  final Decimal income;
  final Decimal expense;
  Decimal get net => income - expense;
  final List<CategoryTotal> categories;

  /// 환산하지 못해 합계에서 빠진 거래.
  final List<MissingRate> missingRates;
  final int transactionCount;
}

class MonthTrend {
  const MonthTrend({required this.month, required this.income, required this.expense});

  YearMonth get id => month;
  final YearMonth month;
  final Decimal income;
  final Decimal expense;

  @override
  bool operator ==(Object other) =>
      other is MonthTrend && other.month == month && other.income == income && other.expense == expense;

  @override
  int get hashCode => Object.hash(month, income, expense);
}

/// 기준 통화 통계. 각 거래는 '거래일의 환율'로 환산한다(F25).
/// 이체는 자산 간 이동이므로 수입·지출 통계에서 뺀다.
class StatisticsCalculator {
  StatisticsCalculator({required this.baseCurrency, required this.rates});

  CurrencyCode baseCurrency;
  ExchangeRateTable rates;

  ConvertedAmount? convert(TransactionRecord record) =>
      rates.convert(Money(record.amount, record.currency), to: baseCurrency, on: record.day);

  PeriodSummary summarize(Iterable<TransactionRecord> records, DayRange range) {
    var income = Decimal.zero;
    var expense = Decimal.zero;
    final byCategory = <String, ({TransactionKind kind, String name, Decimal amount})>{};
    final missing = <MissingRate>{};
    var count = 0;

    for (final record in records) {
      if (!range.contains(record.day) || record.kind == TransactionKind.transfer) continue;
      count += 1;
      final converted = convert(record);
      if (converted == null) {
        missing.add(MissingRate(currency: record.currency, day: record.day));
        continue;
      }
      final value = converted.converted.amount;
      if (record.kind == TransactionKind.income) {
        income += value;
      } else {
        expense += value;
      }

      final category = record.categoryName;
      final name = (category == null || category.isEmpty) ? '미분류' : category;
      final key = '${record.kind.name}|$name';
      final previous = byCategory[key];
      byCategory[key] = (kind: record.kind, name: name, amount: (previous?.amount ?? Decimal.zero) + value);
    }

    final categories = byCategory.values.map((entry) {
      final total = entry.kind == TransactionKind.income ? income : expense;
      final share = total == Decimal.zero ? 0.0 : (entry.amount / total).toDouble();
      return CategoryTotal(kind: entry.kind, name: entry.name, amount: entry.amount, share: share);
    }).toList()
      ..sort((a, b) {
        final byKind = a.kind.name.compareTo(b.kind.name);
        return byKind != 0 ? byKind : b.amount.compareTo(a.amount);
      });

    return PeriodSummary(
      baseCurrency: baseCurrency,
      income: income,
      expense: expense,
      categories: categories,
      missingRates: missing.toList()..sort(),
      transactionCount: count,
    );
  }

  List<MonthTrend> trend(List<TransactionRecord> records, List<YearMonth> months) => months.map((month) {
        final summary = summarize(records, DayRange.month(month));
        return MonthTrend(month: month, income: summary.income, expense: summary.expense);
      }).toList();
}

class NetWorth {
  const NetWorth({required this.baseCurrency, required this.total, required this.missingCurrencies});

  final CurrencyCode baseCurrency;
  final Decimal total;

  /// 오늘 환율이 없어 합계에서 빠진 통화.
  final List<CurrencyCode> missingCurrencies;
}

/// 계좌 잔액. 잔액은 계좌 통화로 계산하고, 총자산은 '오늘 환율'로 환산한다.
abstract final class BalanceCalculator {
  /// [drawsFrom] 체크카드 id → 연결된 은행 계좌 id. 그 카드의 거래는 은행 잔액에서 바로 더하고 뺀다.
  static Map<String, Decimal> balances({
    required List<AccountRecord> accounts,
    required Iterable<TransactionRecord> transactions,
    LocalDay? through,
    Map<String, String> drawsFrom = const {},
  }) {
    final result = {for (final a in accounts) a.id: a.openingBalance};
    void add(String account, Decimal value) {
      final id = drawsFrom[account] ?? account;
      result[id] = (result[id] ?? Decimal.zero) + value;
    }

    for (final record in transactions) {
      if (through != null && record.day > through) continue;
      switch (record.kind) {
        case TransactionKind.income:
          add(record.accountId, record.amount);
        case TransactionKind.expense:
          add(record.accountId, -record.amount);
        case TransactionKind.transfer:
          add(record.accountId, -record.amount);
          final counter = record.counterAccountId;
          if (counter != null) add(counter, record.incomingAmount ?? record.amount);
      }
    }
    return result;
  }

  static NetWorth netWorth({
    required Map<String, Decimal> balances,
    required List<AccountRecord> accounts,
    required CurrencyCode baseCurrency,
    required ExchangeRateTable rates,
    required LocalDay on,
  }) {
    var total = Decimal.zero;
    final missing = <CurrencyCode>{};
    for (final account in accounts) {
      final balance = balances[account.id] ?? account.openingBalance;
      final converted = rates.convert(Money(balance, account.currency), to: baseCurrency, on: on);
      if (converted != null) {
        total += converted.converted.amount;
      } else {
        missing.add(account.currency);
      }
    }
    return NetWorth(baseCurrency: baseCurrency, total: total, missingCurrencies: missing.toList()..sort());
  }
}
