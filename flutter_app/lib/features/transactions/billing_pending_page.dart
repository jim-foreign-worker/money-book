import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../data/ledger_snapshot.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../l10n/tr.dart';
import '../../ui/amount_input.dart';
import '../../ui/components.dart';
import '../settings/settings_common.dart';
import 'transaction_editor.dart';

/// 카드사 청구 금액이 아직 안 나온 해외 결제 목록. 명세서와 견줘 실제 청구 금액으로 확정한다.
class BillingPendingPage extends ConsumerWidget {
  const BillingPendingPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(billingPendingProvider);
    final small = Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.outline);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, '청구 전 해외 결제')),
        actions: [TextButton(onPressed: () => Navigator.of(context).maybePop(), child: Text(tr(context, '완료')))],
      ),
      body: SettingsBody(
        child: SnapshotBuilder(
          builder: (context, snap) => asyncView(pending, (list) {
            if (list.isEmpty) return Center(child: Text(tr(context, '청구 전인 해외 결제가 없습니다'), style: small));
            return ListView(padding: const EdgeInsets.all(12), children: [
              for (final item in list)
                Card(
                  key: ValueKey('billing.${item.id}'),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                    child: Column(children: [
                      InkWell(
                        onTap: () => Navigator.push(
                            context, MaterialPageRoute<void>(builder: (_) => TransactionEditorPage(item: item))),
                        child: SettingsTxnRow(item: item, snap: snap),
                      ),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: TextButton(
                          key: ValueKey('billing.confirm.${item.id}'),
                          onPressed: () => _confirm(context, ref, snap, item),
                          child: Text(tr(context, '청구 금액 입력')),
                        ),
                      ),
                    ]),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 16),
                child: Text(tr(context, '지금 금액은 환율로 계산한 예상입니다. 카드 명세서의 청구 금액을 넣으면 확정되고, 결제한 외화 금액은 기록으로 남습니다.'), style: small),
              ),
            ]);
          }),
        ),
      ),
    );
  }

  Future<void> _confirm(BuildContext context, WidgetRef ref, LedgerSnapshot snap, Txn item) async {
    final amount = await showDialog<Decimal>(
      context: context,
      builder: (_) => _BilledAmountDialog(item: item, estimate: Money(item.amount, snap.currencyOf(item))),
    );
    if (amount != null) await ref.read(repositoryProvider).confirmBilling(item.id, amount);
  }
}

class _BilledAmountDialog extends StatefulWidget {
  const _BilledAmountDialog({required this.item, required this.estimate});

  final Txn item;
  final Money estimate;

  @override
  State<_BilledAmountDialog> createState() => _BilledAmountDialogState();
}

class _BilledAmountDialogState extends State<_BilledAmountDialog> {
  final _controller = TextEditingController();
  bool _filled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_filled) return;
    _filled = true;
    _controller.text = AmountSeparators.of(context).format(widget.estimate.amount);
    _controller.selection = TextSelection(baseOffset: 0, extentOffset: _controller.text.length);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final amount = AmountSeparators.of(context).parse(_controller.text)?.abs();
    return AlertDialog(
      title: Text(tr(context, '청구 금액 입력')),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr(context, '결제 %@ · 예상 %@', [formatMoney(context, widget.item.original!), formatMoney(context, widget.estimate)])),
        const SizedBox(height: 8),
        TextField(
          key: const Key('billing.amount'),
          controller: _controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [AmountInputFormatter(AmountSeparators.of(context))],
          decoration: InputDecoration(labelText: tr(context, '청구 금액'), suffixText: widget.estimate.currency.code),
          onChanged: (_) => setState(() {}),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr(context, '취소'))),
        FilledButton(
          key: const Key('billing.save'),
          onPressed: amount == null || amount <= Decimal.zero ? null : () => Navigator.pop(context, amount),
          child: Text(tr(context, '확정')),
        ),
      ],
    );
  }
}
