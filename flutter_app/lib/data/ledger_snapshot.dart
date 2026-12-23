import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/currency_code.dart';
import '../core/ledger/budget_check.dart';
import '../core/ledger/monthly_schedule.dart';
import '../core/ledger/statistics.dart';
import '../core/local_day.dart';
import '../core/money.dart';
import '../core/rates/exchange_rate_table.dart';
import '../core/records.dart';
import 'models.dart';
import 'providers.dart';
import 'repository.dart';

/// 화면 계산에 필요한 것을 한데 모은 값: 기준 통화, 계좌, 분류, 환율표, 통계 계산기.
class LedgerSnapshot {
  LedgerSnapshot({
    required this.household,
    required this.accounts,
    required this.categories,
    required List<RateRow> rates,
  })  : accountById = {for (final a in accounts) a.id: a},
        categoryById = {for (final c in categories) c.id: c},
        rateTable = ExchangeRateTable(
          rates: rates.map((r) => ExchangeRate(
                day: r.day, base: r.base, quote: r.quote, rate: r.rate,
                source: r.isManual ? RateSource.manual : RateSource.provider,
              )),
        ) {
    calculator = StatisticsCalculator(baseCurrency: household.baseCurrency, rates: rateTable);
  }

  final Household household;
  final List<Account> accounts;
  final List<Category> categories;
  final Map<String, Account> accountById;
  final Map<String, Category> categoryById;
  final ExchangeRateTable rateTable;
  late final StatisticsCalculator calculator;

  CurrencyCode get baseCurrency => household.baseCurrency;

  /// 대분류(소분류면 부모).
  Category? topCategory(String? id) {
    final c = categoryById[id];
    if (c == null) return null;
    return c.parentId == null ? c : (categoryById[c.parentId] ?? c);
  }

  CurrencyCode currencyOf(Txn t) => accountById[t.accountId]?.currency ?? CurrencyCode.krw;

  /// 통계용 값. 계좌가 지워졌거나 안 보이는 거래는 null.
  TransactionRecord? record(Txn t) {
    final account = accountById[t.accountId];
    if (account == null) return null;
    final c = categoryById[t.categoryId];
    final top = topCategory(t.categoryId);
    return t.record(
      currency: account.currency,
      categoryName: top?.name,
      subcategoryName: c != null && c.parentId != null ? c.name : null,
    );
  }

  List<TransactionRecord> records(Iterable<Txn> items) => items.map(record).whereType<TransactionRecord>().toList();

  /// "식비 > 외식" 또는 "미분류"(null).
  String? categoryLabel(String? id) {
    final c = categoryById[id];
    if (c == null) return null;
    final parent = c.parentId == null ? null : categoryById[c.parentId];
    return parent == null ? c.name : '${parent.name} > ${c.name}';
  }

  /// 체크카드로 쓴 돈이 바로 빠지는 은행 계좌. 체크카드가 아니거나, 연결이 없거나, 통화가 다르면 null.
  Account? debitAccountOf(Account card) {
    if (card.kind != AccountKind.checkCard) return null;
    final bank = accountById[card.paymentAccountId];
    return bank != null && bank.kind != AccountKind.checkCard && bank.currency == card.currency ? bank : null;
  }

  /// 계좌별 잔액. 연결된 체크카드의 거래는 은행 계좌에 반영한다(거래의 계좌는 카드 그대로).
  Map<String, Decimal> balances(List<Txn> all) => BalanceCalculator.balances(
        accounts: accounts.map((a) => a.record).toList(),
        transactions: records(all),
        drawsFrom: {for (final a in accounts) a.id: ?debitAccountOf(a)?.id},
      );
}

/// 계좌·분류·환율·가계부가 모두 준비되면 값이 생긴다.
final snapshotProvider = Provider<AsyncValue<LedgerSnapshot>>((ref) {
  final household = ref.watch(householdProvider);
  final accounts = ref.watch(accountsProvider);
  final categories = ref.watch(categoriesProvider);
  final rates = ref.watch(ratesProvider);
  for (final v in [household, accounts, categories, rates]) {
    if (v.hasError) return AsyncValue.error(v.error!, v.stackTrace ?? StackTrace.current);
  }
  if (!household.hasValue || !accounts.hasValue || !categories.hasValue || !rates.hasValue) return const AsyncValue.loading();
  return AsyncValue.data(LedgerSnapshot(
    household: household.requireValue,
    accounts: accounts.requireValue,
    categories: categories.requireValue,
    rates: rates.requireValue,
  ));
});

/// 고정 지출: 오늘까지 기록일이 지난 거래를 만든다(앱을 며칠 안 켜도 밀린 달을 채운다).
/// 두 기기가 동기화 전에 같은 달 거래를 각자 만들면 recurring_key 가 같은 것 하나만 남긴다.
Future<int> generateDueRecurring(LedgerRepository repo, {LocalDay? today}) async {
  final now = today ?? LocalDay.today();
  final rules = await repo.recurringRules();
  var created = 0;
  await repo.db.writeTransaction((tx) async {
    final existing = (await tx.getAll('SELECT recurring_key FROM transactions WHERE household_id = ? AND recurring_key IS NOT NULL',
            [repo.householdId]))
        .map((r) => r['recurring_key'] as String)
        .toSet();
    for (final rule in rules) {
      if (!rule.isActive || rule.accountId == null) continue;
      final schedule = MonthlySchedule(
        dayOfMonth: rule.dayOfMonth,
        start: LocalDay.fromDayNumber(rule.startDayNumber),
        end: rule.endDayNumber == null ? null : LocalDay.fromDayNumber(rule.endDayNumber!),
      );
      var last = rule.lastGeneratedDayNumber;
      for (final day in schedule.occurrences(after: rule.lastGenerated, through: now)) {
        last = day.dayNumber;
        final key = rule.keyFor(day);
        if (existing.contains(key)) continue;
        await repo.saveTransaction(
          TxnDraft(day: day, kind: rule.kind, amount: rule.amount, accountId: rule.accountId!, categoryId: rule.categoryId,
              content: rule.content, memo: rule.memo, recurringKey: key),
          tx: tx,
        );
        existing.add(key);
        created++;
      }
      if (last != rule.lastGeneratedDayNumber) {
        await tx.execute('UPDATE recurring_rules SET last_generated_day_number = ? WHERE id = ?', [last, rule.id]);
      }
    }
    // 동기화로 들어온 중복 정리: 먼저 만든 것만 남긴다.
    await tx.execute(
      'DELETE FROM transactions WHERE household_id = ? AND recurring_key IS NOT NULL AND id NOT IN '
      '(SELECT id FROM (SELECT id, ROW_NUMBER() OVER (PARTITION BY recurring_key ORDER BY created_at, id) AS n '
      'FROM transactions WHERE household_id = ? AND recurring_key IS NOT NULL) WHERE n = 1)',
      [repo.householdId, repo.householdId],
    );
  });
  return created;
}

/// 예산 초과 경고 한 건.
class BudgetWarning {
  BudgetWarning({required this.scopeCategory, required this.check, required this.currency});

  /// null = 전체 예산, 아니면 분류 이름.
  final String? scopeCategory;
  final BudgetCheck check;
  final CurrencyCode currency;
}

/// 지출을 저장하기 전에 예산을 넘는지 본다. 예산을 정하지 않았으면 아무 경고도 내지 않는다.
/// [amount] 0 = 이미 저장한 거래만으로 넘었는지(모아서 붙여넣기 뒤).
Future<List<BudgetWarning>> budgetOverruns(
  LedgerRepository repo,
  LedgerSnapshot snap, {
  required Decimal amount,
  required CurrencyCode currency,
  required LocalDay day,
  String? categoryId,
  String? excludingId,
}) async {
  final budgets = await repo.budgets();
  if (!budgets.any((b) => b.amount > Decimal.zero)) return [];
  final base = snap.baseCurrency;
  final month = day.yearMonth;
  final Decimal? added = amount == Decimal.zero
      ? Decimal.zero
      : snap.rateTable.convert(Money(amount, currency), to: base, on: day)?.converted.amount;
  if (added == null) return [];
  final items = await repo.transactionsBetween(month.firstDay.dayNumber, month.lastDay.dayNumber);
  final others = items.where((t) => t.id != excludingId && t.kind == TransactionKind.expense);
  final summary = snap.calculator.summarize(snap.records(others), DayRange.month(month));

  final warnings = <BudgetWarning>[];
  final total = BudgetCheck.afterAdding(added, budget: budgets.amountFor(month), spentBefore: summary.expense);
  if (total != null && total.level == BudgetLevel.over) {
    warnings.add(BudgetWarning(scopeCategory: null, check: total, currency: base));
  }
  final top = snap.topCategory(categoryId);
  if (top != null) {
    final spent = summary.categories.where((c) => c.kind == TransactionKind.expense && c.name == top.name).firstOrNull?.amount ??
        Decimal.zero;
    final check = BudgetCheck.afterAdding(added, budget: budgets.amountFor(month, categoryId: top.id), spentBefore: spent);
    if (check != null && check.level == BudgetLevel.over) {
      warnings.add(BudgetWarning(scopeCategory: top.name, check: check, currency: base));
    }
  }
  return warnings;
}
