import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/local_day.dart';
import '../../core/money.dart';
import '../../core/records.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repository.dart';
import '../../l10n/tr.dart';
import '../../ui/components.dart';
import '../../ui/amount_input.dart';

/// 휴대폰은 전체 화면, 넓은 화면(≥ 720)은 대화상자로 연다.
Future<T?> showFormPage<T>(BuildContext context, Widget Function(BuildContext) builder) {
  if (MediaQuery.sizeOf(context).width >= 720) {
    return showDialog<T>(
      context: context,
      builder: (c) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480, maxHeight: 640),
          child: builder(c),
        ),
      ),
    );
  }
  return Navigator.of(context).push<T>(MaterialPageRoute(fullscreenDialog: true, builder: builder));
}

/// 잔액 수정: 실제 잔액을 넣으면 차액을 지출·수입 거래로 남길지, 기록 없이 시작 잔액만 고칠지 묻는다.
/// Swift BalanceAdjustView 대응.
class BalanceAdjustPage extends ConsumerStatefulWidget {
  const BalanceAdjustPage({super.key, required this.account, required this.currentBalance});

  final Account account;
  final Decimal currentBalance;

  static Future<void> show(BuildContext context, Account account, Decimal currentBalance) =>
      showFormPage<void>(context, (_) => BalanceAdjustPage(account: account, currentBalance: currentBalance));

  @override
  ConsumerState<BalanceAdjustPage> createState() => _BalanceAdjustPageState();
}

class _BalanceAdjustPageState extends ConsumerState<BalanceAdjustPage> {
  final _target = TextEditingController();
  LocalDay _day = LocalDay.today();
  String? _categoryId;
  bool _categoryTouched = false;
  TransactionKind? _lastKind;
  bool _saving = false;

  Account get account => widget.account;

  Decimal? get _difference {
    final target = AmountSeparators.of(context).parse(_target.text);
    return target == null ? null : target - widget.currentBalance;
  }

  TransactionKind get _kind => (_difference ?? Decimal.zero) < Decimal.zero ? TransactionKind.expense : TransactionKind.income;

  @override
  void dispose() {
    _target.dispose();
    super.dispose();
  }

  /// 구분(지출/수입)이 바뀌면 그 구분의 '기타' 분류로 되돌린다(Swift 와 같음).
  void _syncDefaultCategory(List<Category> categories) {
    final kind = _kind;
    if (_lastKind != kind) {
      _lastKind = kind;
      _categoryTouched = false;
      _categoryId = null;
    }
    if (!_categoryTouched && _categoryId == null) {
      _categoryId = categories.where((c) => c.isTopLevel && c.kind == kind && (c.name == '기타' || c.name == tr(context, '기타'))).firstOrNull?.id;
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(categoriesProvider).value ?? const <Category>[];
    _syncDefaultCategory(categories);
    final difference = _difference;
    final changed = difference != null && difference != Decimal.zero;
    final kind = _kind;
    final topLevel = categories.where((c) => c.isTopLevel && c.kind == kind).toList();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.close), tooltip: tr(context, '취소'), onPressed: () => Navigator.pop(context)),
        title: Text(tr(context, '%@ 잔액 수정', [account.name])),
        actions: [
          TextButton(onPressed: changed && !_saving ? () => _ask(difference) : null, child: Text(tr(context, '저장'))),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          ListTile(
            title: Text(tr(context, '현재 잔액')),
            trailing: AmountText(Money(widget.currentBalance, account.currency)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              key: const Key('balanceAdjust.target'),
              controller: _target,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(signed: true, decimal: true),
              inputFormatters: [AmountInputFormatter(AmountSeparators.of(context), allowNegative: true)],
              decoration: InputDecoration(labelText: tr(context, '실제 잔액'), suffixText: account.currency.code),
              onChanged: (_) => setState(() {}),
            ),
          ),
          if (changed)
            ListTile(
              title: Text(tr(context, '차액')),
              trailing: AmountText(Money(difference.abs(), account.currency), kind: kind),
            ),
          SectionFooter(tr(context, '은행 앱에 찍힌 잔액을 넣으세요. 저장할 때 차액을 지출·수입으로 기록할지 묻습니다.')),
          if (changed) ...[
            SectionHeader(tr(context, '지출·수입으로 기록할 때')),
            ListTile(
              title: Text(tr(context, '날짜')),
              trailing: Text(DateFormat.yMMMd(localeOf(context)).format(_day.startDate), style: theme.textTheme.bodyLarge),
              onTap: _pickDay,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: DropdownButtonFormField<String?>(
                key: ValueKey('category-$kind'),
                initialValue: topLevel.any((c) => c.id == _categoryId) ? _categoryId : null,
                decoration: InputDecoration(labelText: tr(context, '분류')),
                items: [
                  DropdownMenuItem<String?>(value: null, child: Text(tr(context, '미분류'))),
                  for (final c in topLevel) DropdownMenuItem<String?>(value: c.id, child: Text(c.name)),
                ],
                onChanged: (v) => setState(() {
                  _categoryId = v;
                  _categoryTouched = true;
                }),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _pickDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _day.startDate,
      firstDate: DateTime(1990),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _day = LocalDay.fromDateTime(picked));
  }

  Future<void> _ask(Decimal difference) async {
    final kind = _kind;
    final money = formatMoney(context, Money(difference.abs(), account.currency));
    final choice = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(kind == TransactionKind.expense ? tr(c, '잔액이 %@ 줄어듭니다', [money]) : tr(c, '잔액이 %@ 늘어납니다', [money])),
        content: Text(kind == TransactionKind.expense
            ? tr(c, '지출로 기록하면 통계에 지출로 잡힙니다. 잔액만 맞추면 통계에는 잡히지 않고 시작 잔액이 바뀝니다.')
            : tr(c, '수입으로 기록하면 통계에 수입으로 잡힙니다. 잔액만 맞추면 통계에는 잡히지 않고 시작 잔액이 바뀝니다.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(tr(c, '취소'))),
          TextButton(onPressed: () => Navigator.pop(c, 'opening'), child: Text(tr(c, '기록 없이 잔액만 맞추기'))),
          FilledButton(
            onPressed: () => Navigator.pop(c, 'record'),
            child: Text(kind == TransactionKind.expense ? tr(c, '지출로 기록') : tr(c, '수입으로 기록')),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    final repo = ref.read(repositoryProvider);
    final content = tr(context, '잔액 수정');
    setState(() => _saving = true);
    try {
      if (choice == 'record') {
        await repo.saveTransaction(TxnDraft(
          day: _day,
          kind: kind,
          amount: difference.abs(),
          accountId: account.id,
          categoryId: _categoryId,
          content: content,
        ));
      } else {
        await adjustOpeningBalance(repo, account, difference);
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showMessage(context, '${tr(context, '저장하지 못했습니다')}: $e');
      }
    }
  }
}

/// 기록 없이 시작 잔액만 [difference] 만큼 고친다. 다른 계좌 값은 그대로 둔다.
Future<void> adjustOpeningBalance(LedgerRepository repo, Account account, Decimal difference) => repo.saveAccount(
      id: account.id,
      name: account.name,
      kind: account.kind,
      currency: account.currency,
      openingBalance: account.openingBalance + difference,
      groupId: account.groupId,
      isPrivate: account.isPrivate,
      isHidden: account.isHidden,
    );
