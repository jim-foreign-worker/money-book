import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/decimal_text.dart';
import '../../core/records.dart';
import '../../data/ledger_snapshot.dart';
import '../../data/models.dart';
import '../../l10n/tr.dart';
import '../../ui/components.dart';
import '../../ui/amount_input.dart';

/// 거래 필터. 비어 있는 조건은 '전부'. Swift TransactionFilter 대응.
class TransactionFilter {
  const TransactionFilter({
    this.kinds = const {},
    this.accountIds = const {},
    this.categoryIds = const {},
    this.includeUncategorized = false,
    this.minAmountText = '',
    this.maxAmountText = '',
    this.photosOnly = false,
  });

  final Set<TransactionKind> kinds;
  final Set<String> accountIds;

  /// 대분류 ID. 소분류 거래도 대분류로 맞춘다.
  final Set<String> categoryIds;

  /// '미분류'(분류 없는 수입·지출)를 분류 하나처럼 고른다.
  final bool includeUncategorized;
  final String minAmountText;
  final String maxAmountText;
  final bool photosOnly;

  bool get isActive =>
      kinds.isNotEmpty ||
      accountIds.isNotEmpty ||
      categoryIds.isNotEmpty ||
      includeUncategorized ||
      minAmountText.isNotEmpty ||
      maxAmountText.isNotEmpty ||
      photosOnly;

  TransactionFilter copyWith({
    Set<TransactionKind>? kinds,
    Set<String>? accountIds,
    Set<String>? categoryIds,
    bool? includeUncategorized,
    String? minAmountText,
    String? maxAmountText,
    bool? photosOnly,
  }) =>
      TransactionFilter(
        kinds: kinds ?? this.kinds,
        accountIds: accountIds ?? this.accountIds,
        categoryIds: categoryIds ?? this.categoryIds,
        includeUncategorized: includeUncategorized ?? this.includeUncategorized,
        minAmountText: minAmountText ?? this.minAmountText,
        maxAmountText: maxAmountText ?? this.maxAmountText,
        photosOnly: photosOnly ?? this.photosOnly,
      );

  bool matches(Txn item, LedgerSnapshot snap) {
    if (kinds.isNotEmpty && !kinds.contains(item.kind)) return false;
    if (accountIds.isNotEmpty) {
      final ids = [item.accountId, ?item.counterAccountId];
      if (!ids.any(accountIds.contains)) return false;
    }
    if (categoryIds.isNotEmpty || includeUncategorized) {
      // 분류 조건을 고르면 분류가 없는 이체는 뺀다.
      if (item.kind == TransactionKind.transfer) return false;
      final top = snap.topCategory(item.categoryId);
      if (top != null) {
        if (!categoryIds.contains(top.id)) return false;
      } else if (!includeUncategorized) {
        return false;
      }
    }
    final min = DecimalText.parseAmount(minAmountText);
    if (min != null && item.amount < min) return false;
    final max = DecimalText.parseAmount(maxAmountText);
    if (max != null && item.amount > max) return false;
    if (photosOnly && item.attachmentCount == 0) return false;
    return true;
  }
}

/// 필터 화면. 닫을 때 고른 필터를 돌려준다.
class TransactionFilterPage extends ConsumerStatefulWidget {
  const TransactionFilterPage({super.key, required this.initial});

  final TransactionFilter initial;

  @override
  ConsumerState<TransactionFilterPage> createState() => _TransactionFilterPageState();
}

class _TransactionFilterPageState extends ConsumerState<TransactionFilterPage> {
  late TransactionFilter filter = widget.initial;
  late final minController = TextEditingController(text: _shown(widget.initial.minAmountText));
  late final maxController = TextEditingController(text: _shown(widget.initial.maxAmountText));

  /// 필터에는 기계용 글자(1234.5)로 두고, 칸에는 앱 언어의 기호로 보여 준다.
  String _shown(String canonical) {
    final v = DecimalText.parseAmount(canonical);
    return v == null ? '' : AmountSeparators.of(context).format(v);
  }

  @override
  void dispose() {
    minController.dispose();
    maxController.dispose();
    super.dispose();
  }

  Set<T> _toggle<T>(Set<T> set, T value, bool on) => on ? {...set, value} : ({...set}..remove(value));

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) Navigator.pop(context, filter);
        },
        child: Scaffold(
          appBar: AppBar(
            title: Text(tr(context, '필터')),
            actions: [
              TextButton(
                onPressed: filter.isActive
                    ? () => setState(() {
                          filter = const TransactionFilter();
                          minController.clear();
                          maxController.clear();
                        })
                    : null,
                child: Text(tr(context, '초기화')),
              ),
              TextButton(onPressed: () => Navigator.pop(context, filter), child: Text(tr(context, '완료'))),
            ],
          ),
          body: SnapshotBuilder(
            builder: (context, snap) => ListView(children: [
              SectionHeader(tr(context, '구분')),
              for (final kind in TransactionKind.values)
                SwitchListTile(
                  title: Text(tr(context, kind.title)),
                  value: filter.kinds.contains(kind),
                  onChanged: (on) => setState(() => filter = filter.copyWith(kinds: _toggle(filter.kinds, kind, on))),
                ),
              SectionHeader(tr(context, '금액')),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      controller: minController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [AmountInputFormatter(AmountSeparators.of(context))],
                      decoration: InputDecoration(labelText: tr(context, '최소')),
                      onChanged: (v) => setState(() => filter = filter.copyWith(minAmountText: AmountSeparators.of(context).normalize(v))),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: TextField(
                      controller: maxController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [AmountInputFormatter(AmountSeparators.of(context))],
                      decoration: InputDecoration(labelText: tr(context, '최대')),
                      onChanged: (v) => setState(() => filter = filter.copyWith(maxAmountText: AmountSeparators.of(context).normalize(v))),
                    ),
                  ),
                ]),
              ),
              SectionFooter(tr(context, '거래 통화 그대로의 금액입니다.')),
              SectionHeader(tr(context, '계좌')),
              for (final account in snap.accounts)
                SwitchListTile(
                  title: Text('${account.name} (${account.currency.code})'),
                  value: filter.accountIds.contains(account.id),
                  onChanged: (on) =>
                      setState(() => filter = filter.copyWith(accountIds: _toggle(filter.accountIds, account.id, on))),
                ),
              for (final kind in [TransactionKind.expense, TransactionKind.income]) ...[
                SectionHeader(tr(context, kind == TransactionKind.expense ? '지출 분류' : '수입 분류')),
                for (final category in snap.categories.where((c) => c.parentId == null && c.kind == kind))
                  SwitchListTile(
                    title: Text(category.name),
                    value: filter.categoryIds.contains(category.id),
                    onChanged: (on) => setState(
                        () => filter = filter.copyWith(categoryIds: _toggle(filter.categoryIds, category.id, on))),
                  ),
              ],
              const Divider(),
              SwitchListTile(
                title: Text(tr(context, '미분류')),
                value: filter.includeUncategorized,
                onChanged: (on) => setState(() => filter = filter.copyWith(includeUncategorized: on)),
              ),
              SectionFooter(tr(context,
                  '분류를 하나도 고르지 않으면 모든 거래를 보여 줍니다. 고른 분류(미분류 포함)의 수입·지출만 남기고, 이체는 뺍니다.')),
              SwitchListTile(
                title: Text(tr(context, '사진 있는 거래만')),
                value: filter.photosOnly,
                onChanged: (on) => setState(() => filter = filter.copyWith(photosOnly: on)),
              ),
              const SizedBox(height: 24),
            ]),
          ),
        ),
      );
}
