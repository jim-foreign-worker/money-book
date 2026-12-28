import 'dart:io';

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_settings.dart';
import '../../core/currency_code.dart';
import '../../core/ledger/budget_check.dart';
import '../../core/ledger/statistics.dart';
import '../../core/local_day.dart';
import '../../core/money.dart';
import '../../core/records.dart';
import '../../core/week_start.dart';
import '../../data/ledger_snapshot.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../l10n/tr.dart';
import '../../ui/components.dart';
import '../settings/budget_page.dart';
import '../settings/settings_common.dart';

/// 거래 화면 위쪽 탭: 일일 · 달력 · 월별 · 요약.
enum LedgerTab {
  daily('일일'),
  calendar('달력'),
  monthly('월별'),
  summary('요약');

  const LedgerTab(this.titleKey);
  final String titleKey;

  static LedgerTab fromName(String? name) => values.firstWhere((t) => t.name == name, orElse: () => daily);
}

/// 거래마다 첫 사진 미리보기 경로(목록 행에 보여 준다).
final firstThumbnailsProvider = StreamProvider<Map<String, String>>((ref) {
  final repo = ref.watch(repositoryProvider);
  return repo.db
      .watch('SELECT a.transaction_id, f.thumb_path FROM attachments a JOIN attachment_files f ON f.id = a.id '
          'WHERE a.household_id = ? AND f.thumb_path IS NOT NULL ORDER BY a.sort_order DESC, a.created_at DESC', parameters: [repo.householdId])
      .map((rows) => {for (final r in rows) r['transaction_id'] as String: r['thumb_path'] as String});
});

/// 통화 기호 없이 짧게(달력 칸용). KRW·VND 는 소수 없음.
String compactNumber(BuildContext context, Decimal amount, CurrencyCode currency) {
  final f = NumberFormat.decimalPattern(localeOf(context))
    ..minimumFractionDigits = 0
    ..maximumFractionDigits = currency.minorUnits;
  return f.format(amount.round(scale: currency.minorUnits).toDouble());
}

/// 날짜별 수입·지출 합계(기준 통화, 그날 환율).
class DayTotals {
  Decimal income = Decimal.zero;
  Decimal expense = Decimal.zero;
  Decimal get net => income - expense;

  static Map<int, DayTotals> make(List<Txn> items, LedgerSnapshot snap) {
    final result = <int, DayTotals>{};
    for (final item in items) {
      if (item.kind == TransactionKind.transfer) continue;
      final record = snap.record(item);
      final converted = record == null ? null : snap.calculator.convert(record);
      if (converted == null) continue;
      final totals = result.putIfAbsent(item.day.dayNumber, DayTotals.new);
      if (item.kind == TransactionKind.income) {
        totals.income += converted.converted.amount;
      } else {
        totals.expense += converted.converted.amount;
      }
    }
    return result;
  }
}

// ───────── 일일 ─────────

/// 날짜별 묶음. 머리글에 그날 수입·지출(기준 통화).
List<Widget> dailySections(
  BuildContext context,
  LedgerSnapshot snap,
  List<Txn> items, {
  required void Function(Txn) onEdit,
  required void Function(Txn) onDelete,
}) {
  final byDay = <int, List<Txn>>{};
  for (final t in items) {
    byDay.putIfAbsent(t.day.dayNumber, () => []).add(t);
  }
  final days = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
  final base = snap.baseCurrency;
  return [
    for (final dayNumber in days) ...() {
      final group = byDay[dayNumber]!;
      final day = LocalDay.fromDayNumber(dayNumber);
      final summary = snap.calculator.summarize(snap.records(group), DayRange(day, day));
      final caption = Theme.of(context).textTheme.bodySmall;
      return <Widget>[
        Container(
          color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
          // 큰 글씨에서는 금액이 날짜 아래 줄로 내려가고, 그래도 길면 줄여서 보여 준다.
          child: SizedBox(
            width: double.infinity,
            child: Wrap(alignment: WrapAlignment.spaceBetween, spacing: 8, children: [
              Text(dayTitle(context, day), style: caption),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (summary.income > Decimal.zero)
                    AmountText(Money(summary.income, base), kind: TransactionKind.income, style: caption),
                  if (summary.income > Decimal.zero && summary.expense > Decimal.zero) const SizedBox(width: 8),
                  if (summary.expense > Decimal.zero)
                    AmountText(Money(summary.expense, base), kind: TransactionKind.expense, style: caption),
                ]),
              ),
            ]),
          ),
        ),
        for (final item in group)
          Dismissible(
            key: ValueKey(item.id),
            direction: DismissDirection.endToStart,
            background: Container(
              color: Colors.red,
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 20),
              child: const Icon(Icons.delete, color: Colors.white),
            ),
            onDismissed: (_) => onDelete(item),
            child: TransactionRow(item: item, snap: snap, onTap: () => onEdit(item)),
          ),
      ];
    }(),
  ];
}

class TransactionRow extends ConsumerWidget {
  /// 내용·결제 수단 칸의 최대 폭. 넘으면 말줄임표로 자른다.
  static const _contentMaxWidth = 180.0;

  const TransactionRow({super.key, required this.item, required this.snap, required this.onTap});

  final Txn item;
  final LedgerSnapshot snap;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final thumb = ref.watch(firstThumbnailsProvider).value?[item.id];
    final secondary = Theme.of(context).colorScheme.outline;
    final account = snap.accountById[item.accountId];
    final counter = snap.accountById[item.counterAccountId];
    final category = snap.categoryById[item.categoryId];
    // 한 줄 배치: [분류] [내가 적은 내용 / 결제 수단] [금액]. 내가 적은 내용이 가장 눈에 띄게 한다.
    final isTransfer = item.kind == TransactionKind.transfer;
    final accountName = account?.name ?? tr(context, '계좌 없음');
    final route = '$accountName → ${counter?.name ?? '?'}';
    final categoryLabel = isTransfer ? tr(context, '이체') : (category?.name ?? tr(context, '미분류'));
    final hasContent = item.content.isNotEmpty;
    // 내용이 없으면 이체는 경로를, 그 밖에는 분류 이름을 흐리게 대신 보여 준다.
    final title = hasContent ? item.content : (isTransfer ? route : categoryLabel);
    final String? subtitle = isTransfer ? (hasContent ? route : null) : accountName;
    final currency = account?.currency ?? snap.baseCurrency;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(children: [
          SizedBox(
            width: 64,
            child: _CategoryLabel(categoryLabel, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: secondary)),
          ),
          const SizedBox(width: 8),
          if (thumb != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.file(File(thumb), width: 40, height: 40, fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox(width: 40, height: 40)),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            // 내용이 길어도 금액 쪽으로 붙지 않게 폭을 제한한다.
            child: Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: _contentMaxWidth),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(
                  child: Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: hasContent
                          ? Theme.of(context).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600)
                          : isTransfer
                              // 내용 없는 이체의 경로는 작게(본문의 약 70%) 흐리게
                              ? Theme.of(context).textTheme.bodySmall?.copyWith(color: secondary)
                              : Theme.of(context).textTheme.bodyLarge?.copyWith(color: secondary)),
                ),
                if (item.sourceMessage.isNotEmpty) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.sms_outlined, size: 13, color: secondary, semanticLabel: tr(context, '문자로 기록')),
                ],
                if (item.pendingCancelMessage.isNotEmpty) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.feedback_outlined, size: 13, color: Colors.orange, semanticLabel: tr(context, '확인할 승인 취소')),
                ],
                if (item.refundPending) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.currency_exchange, size: 13, color: Colors.teal, semanticLabel: tr(context, '환급 예정')),
                ],
                if (item.attachmentCount > 1) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.photo_outlined, size: 13, color: secondary),
                  Text('${item.attachmentCount}', style: TextStyle(fontSize: 11, color: secondary)),
                ],
              ]),
              if (subtitle != null)
                Text(subtitle,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: secondary)),
                ]),
              ),
            ),
          ),
          const SizedBox(width: 8),
          // 큰 글씨에서 금액이 화면 밖으로 넘치거나 내용을 밀어내지 않게 화면 폭의 45%까지만 쓴다.
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.45),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                AmountText(Money(item.amount, currency), kind: item.kind),
                if (item.original != null) ForeignAmountText(item: item),
                if (item.kind == TransactionKind.transfer &&
                    item.incomingAmount != null &&
                    counter != null &&
                    counter.currency != currency)
                  Text('→ ${formatMoney(context, Money(item.incomingAmount!, counter.currency))}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: secondary)),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

// ───────── 달력 ─────────

/// 한 달 달력. 칸마다 수입(파랑)·지출(빨강)·합계(둘 다 있을 때). 주 시작 요일은 설정(기본: 기기 지역)을 따른다.
class CalendarSection extends ConsumerWidget {
  const CalendarSection({super.key, required this.month, required this.items, required this.snap, required this.selectedDay, required this.onSelect});

  final YearMonth month;
  final List<Txn> items;
  final LedgerSnapshot snap;
  final LocalDay? selectedDay;
  final ValueChanged<LocalDay?> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final totals = DayTotals.make(items, snap);
    final base = snap.baseCurrency;
    final firstWeekday = ref.watch(firstWeekdayProvider);
    final leading = leadingBlankDays(firstDayWeekday: month.firstDay.weekday, firstWeekday: firstWeekday);
    final days = month.days;
    final cells = <LocalDay?>[...List.filled(leading, null), ...days];
    while (cells.length % 7 != 0) {
      cells.add(null);
    }
    final symbols = DateFormat.EEEEE(localeOf(context));
    // 2023-01-02 는 월요일(weekday 1). 칸마다 그 칸의 요일 이름.
    final weekdayNames = [
      for (var i = 0; i < 7; i++) symbols.format(DateTime(2023, 1, 1 + weekdayOfColumn(i, firstWeekday))),
    ];
    final today = LocalDay.today();
    final border = Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.5);

    // 일요일 빨강, 토요일 파랑 — 어느 칸에 오든 요일을 따른다.
    Color? weekdayColor(int column) => switch (weekdayOfColumn(column, firstWeekday)) {
          DateTime.sunday => Colors.red,
          DateTime.saturday => Colors.blue,
          _ => null,
        };

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(children: [
        Row(children: [
          for (var i = 0; i < 7; i++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(weekdayNames[i],
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11, color: weekdayColor(i) ?? Theme.of(context).colorScheme.outline)),
              ),
            ),
        ]),
        // 큰 글씨 설정이면 칸도 같은 비율로 키운다(64 고정이면 날짜·금액 세 줄이 넘친다).
        for (var row = 0, cellHeight = MediaQuery.textScalerOf(context).scale(64); row < cells.length ~/ 7; row++)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (var col = 0; col < 7; col++)
              Expanded(child: () {
                final day = cells[row * 7 + col];
                if (day == null) return SizedBox(height: cellHeight);
                final t = totals[day.dayNumber];
                final isSelected = day == selectedDay;
                // 수입·지출·합계 세 줄이 칸(기본 64px)에 들어가도록 줄 높이를 고정한다(기본 줄 높이면 2px 넘친다).
                const style = TextStyle(fontSize: 10, height: 1.2, fontFeatures: [FontFeature.tabularFigures()]);
                Widget amount(Decimal value, Color? color) => FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(compactNumber(context, value, base), style: style.copyWith(color: color), maxLines: 1),
                    );
                return InkWell(
                  onTap: () => onSelect(isSelected ? null : day),
                  child: Container(
                    height: cellHeight,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: isSelected ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.15) : null,
                      border: Border.all(color: border, width: 0.5),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text('${day.day}',
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.2,
                            fontWeight: day == today ? FontWeight.bold : FontWeight.normal,
                            color: weekdayColor(col),
                          )),
                      const Spacer(),
                      if (t != null) ...[
                        if (t.income > Decimal.zero) amount(t.income, Colors.blue),
                        if (t.expense > Decimal.zero) amount(t.expense, Colors.red),
                        if (t.income > Decimal.zero && t.expense > Decimal.zero) amount(t.net, null),
                      ],
                    ]),
                  ),
                );
              }()),
          ]),
      ]),
    );
  }
}

// ───────── 월별 ─────────

/// 그해 12개월 수입·지출·합계. 누르면 그달 일일 목록으로.
List<Widget> monthlySection(BuildContext context, LedgerSnapshot snap, int year, List<Txn> items, ValueChanged<YearMonth> onPick) {
  final records = snap.records(items);
  final base = snap.baseCurrency;
  final caption = Theme.of(context).textTheme.bodySmall;
  return [
    for (var number = 12; number >= 1; number--) () {
      final month = YearMonth(year, number);
      final summary = snap.calculator.summarize(records, DayRange.month(month));
      return Opacity(
        opacity: summary.transactionCount == 0 ? 0.4 : 1,
        child: InkWell(
          onTap: () => onPick(month),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(children: [
              SizedBox(
                width: MediaQuery.textScalerOf(context).scale(72).clamp(72, 140).toDouble(),
                child: Text(monthShort(context, month)),
              ),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    AmountText(Money(summary.income, base), kind: TransactionKind.income, style: caption),
                    AmountText(Money(summary.expense, base), kind: TransactionKind.expense, style: caption),
                    AmountText(Money(summary.net, base), style: caption?.copyWith(fontWeight: FontWeight.bold)),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      );
    }(),
  ];
}

// ───────── 요약 ─────────

String spendingGroupKey(AccountKind kind) => switch (kind) {
      AccountKind.creditCard => '지출 (카드)',
      AccountKind.checkCard => '지출 (체크카드)',
      _ => '지출 (현금, 은행)',
    };

/// 이번 달 지출을 계좌 종류별로(현금·은행 / 카드 / 체크카드), 그리고 예산 진행 상황.
/// [items] 필터·검색을 거친 그달 거래, [budgetItems] 필터와 무관한 그달 전체 거래.
List<Widget> summarySections(
  BuildContext context,
  LedgerSnapshot snap, {
  required YearMonth month,
  required List<Txn> items,
  required List<Txn> budgetItems,
  required List<Budget> budgets,
  String spendingTitle = '자산',
}) {
  final base = snap.baseCurrency;
  final summary = snap.calculator.summarize(snap.records(budgetItems), DayRange.month(month));
  final totals = <String, Decimal>{};
  for (final item in items) {
    if (item.kind != TransactionKind.expense) continue;
    final record = snap.record(item);
    final converted = record == null ? null : snap.calculator.convert(record);
    if (converted == null) continue;
    final key = spendingGroupKey(snap.accountById[item.accountId]?.kind ?? AccountKind.bank);
    totals[key] = (totals[key] ?? Decimal.zero) + converted.converted.amount;
  }
  final groups = totals.keys.toList()..sort();
  final total = budgets.amountFor(month);
  final secondary = Theme.of(context).colorScheme.outline;

  return [
    SectionHeader(tr(context, spendingTitle)),
    for (final key in groups)
      ListTile(dense: true, title: Text(tr(context, key)), trailing: AmountText(Money(totals[key]!, base))),
    if (groups.isEmpty)
      ListTile(dense: true, title: Text(tr(context, '이번 달 지출이 없습니다'), style: TextStyle(color: secondary))),
    SectionHeader(tr(context, '예산')),
    if (total != null)
      BudgetProgressRow(title: tr(context, '전체 예산 (분류별 합계)'), check: BudgetCheck(budget: total, spent: summary.expense), currency: base)
    else
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Text(tr(context, '예산이 없습니다. 분류별 예산을 정하면 넘을 때 알려 드립니다.'),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: secondary)),
      ),
    for (final category in snap.categories.where((c) => c.parentId == null && c.kind == TransactionKind.expense))
      if (budgets.amountFor(month, categoryId: category.id) case final amount?)
        BudgetProgressRow(
          title: category.name,
          check: BudgetCheck(
            budget: amount,
            spent: summary.categories
                    .where((c) => c.kind == TransactionKind.expense && c.name == category.name)
                    .firstOrNull
                    ?.amount ??
                Decimal.zero,
          ),
          currency: base,
        ),
    ListTile(
      leading: const Icon(Icons.tune),
      title: Text(tr(context, '예산 설정')),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const BudgetPage())),
    ),
    if (total != null) SectionFooter(tr(context, '예산은 필터·검색과 상관없이 그달 전체 지출로 계산합니다.')),
  ];
}

/// 예산 막대: 이름 · 사용 / 예산 · % · 남은 금액(넘으면 빨강).
class BudgetProgressRow extends StatelessWidget {
  const BudgetProgressRow({super.key, required this.title, required this.check, required this.currency});

  final String title;
  final BudgetCheck check;
  final CurrencyCode currency;

  @override
  Widget build(BuildContext context) {
    final color = switch (check.level) {
      BudgetLevel.ok => Colors.green,
      BudgetLevel.near => Colors.orange,
      BudgetLevel.over => Colors.red,
    };
    final caption = Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.outline,
          fontFeatures: const [FontFeature.tabularFigures()],
        );
    final percent = NumberFormat.percentPattern(localeOf(context)).format(check.ratio);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(title)),
          Text(percent, style: TextStyle(fontWeight: FontWeight.bold, color: color)),
        ]),
        const SizedBox(height: 4),
        LinearProgressIndicator(value: check.ratio.clamp(0, 1), color: color, backgroundColor: color.withValues(alpha: 0.15)),
        const SizedBox(height: 4),
        Wrap(alignment: WrapAlignment.spaceBetween, spacing: 8, children: [
          Text('${formatMoney(context, Money(check.spent, currency))} / ${formatMoney(context, Money(check.budget, currency))}',
              style: caption),
          if (check.level == BudgetLevel.over)
            Text(tr(context, '%@ 초과', [formatMoney(context, Money(-check.remaining, currency))]),
                style: caption?.copyWith(color: Colors.red))
          else
            Text(tr(context, '%@ 남음', [formatMoney(context, Money(check.remaining, currency))]), style: caption),
        ]),
      ]),
    );
  }
}

/// 상단 수입·지출·합계 칸.
class SummaryCells extends StatelessWidget {
  const SummaryCells({super.key, required this.summary});

  final PeriodSummary summary;

  @override
  Widget build(BuildContext context) {
    Widget cell(String key, Decimal amount, TransactionKind? kind) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr(context, key), style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.outline)),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: AmountText(Money(amount, summary.baseCurrency),
                  kind: kind, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
            ),
          ]),
        );
    // 칸 사이를 띄운다: 큰 글씨나 긴 금액이 칸을 꽉 채워도 옆 숫자와 붙지 않게.
    return Row(spacing: 12, children: [
      cell('수입', summary.income, TransactionKind.income),
      cell('지출', summary.expense, TransactionKind.expense),
      cell('합계', summary.net, null),
    ]);
  }
}

/// 목록 왼쪽의 분류 이름(최대 두 줄). 단어 하나가 칸보다 길면(Household, Transportasi/… 등)
/// 글자 중간에서 줄이 바뀌지 않게 가장 긴 단어가 들어갈 만큼 글자를 줄인다. '/' 뒤에서는 줄을 바꿀 수 있다.
class _CategoryLabel extends StatelessWidget {
  const _CategoryLabel(this.label, {this.style});

  final String label;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
        final text = label.replaceAll('/', '/\u200B');
        final scaler = MediaQuery.textScalerOf(context);
        var longest = 0.0;
        for (final word in text.split(RegExp(r'[\s\u200B]+'))) {
          final painter = TextPainter(
              text: TextSpan(text: word, style: style), textDirection: Directionality.of(context), textScaler: scaler)
            ..layout();
          if (painter.width > longest) longest = painter.width;
          painter.dispose();
        }
        final width = constraints.maxWidth;
        final child = Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: style);
        if (longest <= width) return child;
        return FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: SizedBox(width: longest.ceilToDouble() + 1, child: child),
        );
      });
}
