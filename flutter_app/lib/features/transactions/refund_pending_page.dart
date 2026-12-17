import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/currency_code.dart';
import '../../core/money.dart';
import '../../data/ledger_snapshot.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../l10n/tr.dart';
import '../../ui/components.dart';
import '../settings/settings_common.dart';
import 'transaction_editor.dart';

/// 환급 예정 지출 목록. 돌려받았으면 원래 지출을 지워 잔액을 맞추고, 못 받으면 표시만 푼다.
class RefundPendingPage extends ConsumerWidget {
  const RefundPendingPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(refundPendingProvider);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, '환급 예정')),
        actions: [TextButton(onPressed: () => Navigator.of(context).maybePop(), child: Text(tr(context, '완료')))],
      ),
      body: SettingsBody(
        child: SnapshotBuilder(
          builder: (context, snap) => asyncView(pending, (list) {
            if (list.isEmpty) {
              return Center(child: Text(tr(context, '환급 예정인 지출이 없습니다'), style: TextStyle(color: theme.colorScheme.outline)));
            }
            return ListView(padding: const EdgeInsets.all(12), children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                child: Row(children: [
                  Text(tr(context, '합계')),
                  const Spacer(),
                  Text(refundTotals(list, snap).map((m) => formatMoney(context, m)).join(' · '),
                      style: theme.textTheme.titleMedium),
                ]),
              ),
              for (final item in list)
                Card(
                  key: ValueKey('refund.${item.id}'),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      InkWell(
                        onTap: () => Navigator.push(
                            context, MaterialPageRoute<void>(builder: (_) => TransactionEditorPage(item: item))),
                        child: SettingsTxnRow(item: item, snap: snap),
                      ),
                      if (item.memo.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(item.memo, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline)),
                        ),
                      Row(children: [
                        TextButton(
                          key: ValueKey('refund.done.${item.id}'),
                          style: TextButton.styleFrom(foregroundColor: Colors.red),
                          onPressed: () => _refunded(context, ref, item),
                          child: Text(tr(context, '환급됨 (지출 지우기)')),
                        ),
                        const Spacer(),
                        TextButton(
                          key: ValueKey('refund.clear.${item.id}'),
                          onPressed: () => ref.read(repositoryProvider).setRefundPending(item.id, false),
                          child: Text(tr(context, '환급 예정 해제')),
                        ),
                      ]),
                    ]),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 16),
                child: Text(
                  tr(context, "돌려받았으면 '환급됨'을 눌러 지출을 지우세요. 잔액이 돌려받은 상태로 맞춰집니다. 돌려받지 못했다면 '환급 예정 해제'를 누르면 평범한 지출로 남습니다."),
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
                ),
              ),
            ]);
          }),
        ),
      ),
    );
  }

  Future<void> _refunded(BuildContext context, WidgetRef ref, Txn item) async {
    final ok = await confirmDialog(context,
        title: tr(context, '환급받은 지출 지우기'),
        message: tr(context, '이 지출을 지워 잔액을 돌려받은 상태로 맞춥니다. 이 작업은 되돌릴 수 없습니다.'),
        confirm: tr(context, '지우기'),
        destructive: true);
    if (ok) await ref.read(repositoryProvider).deleteTransactions([item.id]);
  }
}

/// 환급 예정 합계(통화별, 통화 코드 순).
List<Money> refundTotals(List<Txn> items, LedgerSnapshot snap) {
  final sums = <CurrencyCode, Decimal>{};
  for (final t in items) {
    final c = snap.currencyOf(t);
    sums[c] = (sums[c] ?? Decimal.zero) + t.amount;
  }
  final keys = sums.keys.toList()..sort((a, b) => a.code.compareTo(b.code));
  return [for (final c in keys) Money(sums[c]!, c)];
}
