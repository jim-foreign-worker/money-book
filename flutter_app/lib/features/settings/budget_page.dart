import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/currency_code.dart';
import '../../core/ledger/budget_check.dart';
import '../../core/local_day.dart';
import '../../core/money.dart';
import '../../core/records.dart';
import '../../data/ledger_snapshot.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repository.dart';
import '../../l10n/tr.dart';
import '../../services/analytics.dart';
import '../../ui/components.dart';
import '../../ui/amount_input.dart';
import 'settings_common.dart';

/// 그달 지출(기준 통화)을 대분류별로 모은 값.
class BudgetUsage {
  BudgetUsage({required this.total, required this.byTopCategory, required this.missingRateCount});

  final Decimal total;
  final Map<String, Decimal> byTopCategory;

  /// 환율이 없어 합계에서 빠진 거래 수.
  final int missingRateCount;

  static BudgetUsage of(LedgerSnapshot snap, Iterable<Txn> items) {
    var total = Decimal.zero;
    final byTop = <String, Decimal>{};
    var missing = 0;
    for (final t in items) {
      if (t.kind != TransactionKind.expense) continue;
      final record = snap.record(t);
      if (record == null) continue;
      final converted = snap.calculator.convert(record);
      if (converted == null) {
        missing++;
        continue;
      }
      final value = converted.converted.amount;
      total += value;
      final top = snap.topCategory(t.categoryId);
      if (top != null) byTop[top.id] = (byTop[top.id] ?? Decimal.zero) + value;
    }
    return BudgetUsage(total: total, byTopCategory: byTop, missingRateCount: missing);
  }
}

/// 예산 저장 도우미(공유 저장소를 고치지 않으려고 여기 둔다).
extension BudgetPageRepository on LedgerRepository {
  /// 예전 방식의 '전체 예산'(분류 없음) 값은 이제 쓰지 않는다. Swift BudgetView.save 와 같다.
  Future<void> deleteLegacyTotalBudgets() =>
      db.execute('DELETE FROM budgets WHERE household_id = ? AND category_id IS NULL', [householdId]);
}

/// 매월 예산(기준 통화). Swift BudgetView 대응 + 그달만 다른 예산(월별 덮어쓰기).
///
/// 지출 분류별 예산만 넣고, 전체 예산은 그 합계로 계산한다. 비워 둔 분류는 예산이 없고,
/// 모두 비우면 예산 기능(초과 알림 포함)이 꺼진다.
class BudgetPage extends ConsumerStatefulWidget {
  const BudgetPage({super.key});

  @override
  ConsumerState<BudgetPage> createState() => _BudgetPageState();
}

class _BudgetPageState extends ConsumerState<BudgetPage> {
  @override
  void initState() {
    super.initState();
    Analytics.instance.featureUsed('budget');
  }

  YearMonth _month = LocalDay.today().yearMonth;

  @override
  Widget build(BuildContext context) {
    final budgets = ref.watch(budgetsProvider);
    final txns = ref.watch(monthTransactionsProvider(_month));
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, '예산'))),
      body: SettingsBody(
        child: SnapshotBuilder(builder: (context, snap) {
          return asyncView(budgets, (list) {
            final base = snap.baseCurrency;
            final usage = txns.hasValue ? BudgetUsage.of(snap, txns.requireValue) : null;
            final expenseTops = snap.categories.where((c) => c.parentId == null && c.kind == TransactionKind.expense).toList()
              ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
            // 전체 = 지금 있는 지출 대분류 예산의 합(지워진 분류의 남은 값은 세지 않는다).
            final total = expenseTops.fold(Decimal.zero, (s, c) => s + (list.amountFor(_month, categoryId: c.id) ?? Decimal.zero));
            final totalCheck = BudgetCheck.make(budget: total, spent: usage?.total ?? Decimal.zero);

            return ListView(children: [
              Center(child: MonthPicker(month: _month, onChanged: (m) => setState(() => _month = m))),
              ListTile(
                title: Text(tr(context, '전체 예산')),
                trailing: Text(
                  total > Decimal.zero ? formatMoney(context, Money(total, base)) : tr(context, '없음'),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                ),
                subtitle: totalCheck == null ? null : _UsageBar(check: totalCheck, currency: base),
              ),
              SectionFooter(tr(context, '분류별 예산의 합계입니다. 한 달 지출이 예산을 넘으면 저장할 때 알려 드리고, 저장은 막지 않습니다.')),
              if ((usage?.missingRateCount ?? 0) > 0)
                SectionFooter(tr(context, '환율이 없는 거래 %lld건은 합계에서 빠졌습니다', [usage!.missingRateCount])),
              SectionHeader(tr(context, '분류별 예산 (매월)')),
              for (final c in expenseTops) _categoryTile(c, list, base, usage),
              SectionFooter(tr(context, '비워 둔 분류는 예산이 없습니다. 다른 통화 지출은 그날 환율로 기준 통화(%@)로 바꿔 더합니다.', [base.code])),
              SectionFooter(tr(context, '눌러서 매월 예산과 이 달만 다른 예산을 정합니다. 이 달 예산을 비우면 매월 예산을 씁니다.')),
            ]);
          });
        }),
      ),
    );
  }

  Widget _categoryTile(Category c, List<Budget> list, CurrencyCode base, BudgetUsage? usage) {
    final every = list.where((b) => b.categoryId == c.id && b.yearMonthKey == Budget.everyMonthKey).firstOrNull;
    final override = list.where((b) => b.categoryId == c.id && b.yearMonthKey == _month.key).firstOrNull;
    final effective = list.amountFor(_month, categoryId: c.id);
    final check = BudgetCheck.make(budget: effective, spent: usage?.byTopCategory[c.id] ?? Decimal.zero);
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline);
    return ListTile(
      title: Text(c.name),
      onTap: () => _edit(c, every, override, base),
      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text(effective == null ? tr(context, '없음') : formatMoney(context, Money(effective, base)),
            style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
        if (override != null) Text(tr(context, '%@만', [monthShort(context, _month)]), style: small),
      ]),
      subtitle: check == null ? null : _UsageBar(check: check, currency: base),
    );
  }

  Future<void> _edit(Category c, Budget? every, Budget? override, CurrencyCode base) async {
    final everyCtl = TextEditingController(text: every == null ? '' : AmountSeparators.of(context).format(every.amount));
    final monthCtl = TextEditingController(text: override == null ? '' : AmountSeparators.of(context).format(override.amount));
    Decimal? parse(String text) => AmountSeparators.of(context).parse(text)?.abs();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dc) => AlertDialog(
        title: Text(c.name),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: everyCtl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [AmountInputFormatter(AmountSeparators.of(context))],
            decoration: InputDecoration(labelText: tr(dc, '매월'), hintText: tr(dc, '없음'), suffixText: base.code),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: monthCtl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [AmountInputFormatter(AmountSeparators.of(context))],
            decoration: InputDecoration(
              labelText: tr(dc, '%@만', [monthTitle(dc, _month)]),
              hintText: tr(dc, '매월 예산 사용'),
              suffixText: base.code,
            ),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(tr(dc, '취소'))),
          TextButton(onPressed: () => Navigator.pop(dc, true), child: Text(tr(dc, '저장'))),
        ],
      ),
    );
    final everyText = everyCtl.text, monthText = monthCtl.text;
    everyCtl.dispose();
    monthCtl.dispose();
    if (saved != true) return;
    final repo = ref.read(repositoryProvider);
    try {
      await repo.deleteLegacyTotalBudgets();
      await repo.setBudget(categoryId: c.id, amount: parse(everyText) ?? Decimal.zero);
      await repo.setBudget(categoryId: c.id, month: _month, amount: parse(monthText) ?? Decimal.zero);
    } catch (e) {
      if (mounted) showMessage(context, '${tr(context, '저장하지 못했습니다')}: $e');
    }
  }
}

/// 사용액 막대: "₩120,000 / ₩200,000", 80% 이상 주황, 넘으면 빨강.
class _UsageBar extends StatelessWidget {
  const _UsageBar({required this.check, required this.currency});

  final BudgetCheck check;
  final CurrencyCode currency;

  @override
  Widget build(BuildContext context) {
    final color = switch (check.level) {
      BudgetLevel.ok => Theme.of(context).colorScheme.primary,
      BudgetLevel.near => Colors.orange,
      BudgetLevel.over => Colors.red,
    };
    final label = check.level == BudgetLevel.over
        ? tr(context, '%@ 초과', [formatMoney(context, Money(-check.remaining, currency))])
        : tr(context, '%@ 남음', [formatMoney(context, Money(check.remaining, currency))]);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        LinearProgressIndicator(value: check.ratio.clamp(0, 1).toDouble(), color: color, minHeight: 4),
        const SizedBox(height: 2),
        Text('${formatMoney(context, Money(check.spent, currency))} · $label',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: check.level == BudgetLevel.ok ? null : color)),
      ]),
    );
  }
}
