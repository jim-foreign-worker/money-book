import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/currency_code.dart';
import '../../core/decimal_text.dart';
import '../../core/local_day.dart';
import '../../core/money.dart';
import '../../core/records.dart';
import '../../data/ledger_snapshot.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../l10n/tr.dart';
import '../../ui/amount_input.dart';
import '../../ui/components.dart';
import '../settings/settings_common.dart';
import '../transactions/transaction_editor.dart';

/// 서버가 받지 않은 변경. 기기의 값은 서버 값으로 돌아갔으므로, 무엇이 왜 빠졌는지 보여 주고 다시 입력할 수 있게 한다.
class RejectedUploadsPage extends ConsumerWidget {
  const RejectedUploadsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(rejectedUploadsProvider);
    final hasItems = items.value?.isNotEmpty ?? false;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, '서버가 받지 않은 변경')),
        actions: [
          if (hasItems)
            TextButton(
              key: const ValueKey('rejected.clear'),
              onPressed: () => _clearAll(context, ref),
              child: Text(tr(context, '모두 지우기')),
            ),
        ],
      ),
      body: SettingsBody(
        child: SnapshotBuilder(
          builder: (context, snap) => asyncView(items, (list) {
            if (list.isEmpty) {
              return EmptyState(
                icon: Icons.cloud_done_outlined,
                title: tr(context, '서버가 받지 않은 변경이 없습니다'),
                description: tr(context, '모든 변경이 서버에 올라갔습니다.'),
              );
            }
            return ListView(padding: const EdgeInsets.symmetric(vertical: 8), children: [
              SectionFooter(tr(context,
                  '아래 변경은 서버가 받지 않아 다른 기기에 반영되지 않았고, 이 기기의 화면도 서버 값으로 돌아갔습니다. 필요한 것은 다시 입력하고, 확인한 것은 지우세요.')),
              for (final item in list) ...[
                _RejectedTile(item: item, snap: snap),
                const Divider(height: 1),
              ],
            ]);
          }),
        ),
      ),
    );
  }

  Future<void> _clearAll(BuildContext context, WidgetRef ref) async {
    final ok = await confirmDialog(
      context,
      title: tr(context, '목록을 모두 지울까요?'),
      message: tr(context, '이 기기에 남겨 둔 기록만 지웁니다. 서버와 다른 기기에는 영향이 없습니다.'),
      confirm: tr(context, '모두 지우기'),
      destructive: true,
    );
    if (ok) await ref.read(repositoryProvider).clearRejectedUploads();
  }
}

/// 서버가 받지 않은 변경이 있을 때만 보이는 줄(설정·계정 화면). 누르면 목록을 연다.
class RejectedUploadsTile extends ConsumerWidget {
  const RejectedUploadsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(rejectedUploadsProvider).value?.length ?? 0;
    if (n == 0) return const SizedBox.shrink();
    final error = Theme.of(context).colorScheme.error;
    return ListTile(
      key: const ValueKey('rejected.open'),
      leading: Icon(Icons.cloud_off_outlined, color: error),
      title: Text(tr(context, '서버가 받지 않은 변경 %@건', [n]), style: TextStyle(color: error)),
      subtitle: Text(tr(context, '다른 기기에 반영되지 않았습니다. 눌러서 확인하세요.')),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const RejectedUploadsPage())),
    );
  }
}

class _RejectedTile extends ConsumerWidget {
  const _RejectedTile({required this.item, required this.snap});

  final RejectedUpload item;
  final LedgerSnapshot snap;

  bool get _isNewTransaction => item.table == 'transactions' && item.op == 'put';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final detail = _detail(context);
    return Padding(
      key: ValueKey('rejected.${item.id}'),
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(_title(context), style: theme.textTheme.titleSmall)),
          Text(formatCreatedAt(context, item.createdAt),
              style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.outline)),
        ]),
        if (detail.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis),
        ],
        const SizedBox(height: 4),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.error_outline, size: 16, color: theme.colorScheme.error),
          const SizedBox(width: 4),
          Expanded(
            child: Text(tr(context, reasonOf(item.code)),
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
          ),
        ]),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          if (_isNewTransaction)
            TextButton.icon(
              key: ValueKey('rejected.reenter.${item.id}'),
              icon: const Icon(Icons.edit_note, size: 18),
              label: Text(tr(context, '다시 입력')),
              onPressed: () => _reenter(context, ref),
            ),
          TextButton(
            key: ValueKey('rejected.delete.${item.id}'),
            onPressed: () => ref.read(repositoryProvider).deleteRejectedUpload(item.id),
            child: Text(tr(context, '지우기')),
          ),
        ]),
      ]),
    );
  }

  String _title(BuildContext context) {
    final what = switch (item.table) {
      'transactions' => '거래',
      'accounts' => '계좌',
      'account_groups' => '계좌 그룹',
      'categories' => '분류',
      'budgets' => '예산',
      'recurring_rules' => '반복 거래',
      'attachments' => '첨부 사진',
      'exchange_rates' => '환율',
      'import_batches' => '엑셀 업로드',
      'households' => '가계부 설정',
      _ => '기타 항목',
    };
    final action = switch (item.op) {
      'put' => '새로 만듦',
      'delete' => '지움',
      _ => '고침',
    };
    return tr(context, '%@ (%@)', [tr(context, what), tr(context, action)]);
  }

  /// 무엇이었는지 알아볼 수 있는 한 줄. 거래는 날짜·금액·내용, 이름이 있는 것은 이름.
  String _detail(BuildContext context) {
    final d = item.data;
    if (item.table == 'transactions') {
      final parts = <String>[];
      if (d['day_number'] case final int n) parts.add(dayTitle(context, LocalDay.fromDayNumber(n)));
      if (DecimalText.decode(d['amount'] as String?) case final amount?) {
        final currency = snap.accountById[d['account_id']]?.currency;
        parts.add(currency == null ? AmountSeparators.of(context).format(amount) : formatMoney(context, Money(amount, currency)));
      }
      final content = (d['content'] as String?) ?? '';
      final label = content.isNotEmpty ? content : snap.categoryLabel(d['category_id'] as String?);
      if (label != null && label.isNotEmpty) parts.add(label);
      if (snap.accountById[d['account_id']]?.name case final account?) parts.add(account);
      return parts.join(' · ');
    }
    if (d['name'] case final String name when name.isNotEmpty) return name;
    final local = switch (item.table) {
      'accounts' => snap.accountById[item.rowId]?.name,
      'categories' => snap.categoryById[item.rowId]?.name,
      _ => null,
    };
    return local ?? '';
  }

  Future<void> _reenter(BuildContext context, WidgetRef ref) async {
    final d = item.data;
    final prefill = TransactionPrefill(
      kind: TransactionKind.fromName(d['kind'] as String?) ?? TransactionKind.expense,
      day: d['day_number'] is int ? LocalDay.fromDayNumber(d['day_number'] as int) : null,
      amount: DecimalText.decode(d['amount'] as String?),
      original: switch ((DecimalText.decode(d['original_amount'] as String?), CurrencyCode.tryParse((d['original_currency'] as String?) ?? ''))) {
        (final a?, final c?) => Money(a, c),
        _ => null,
      },
      billingPending: d['billing_pending'] == 1,
      content: (d['content'] as String?) ?? '',
      memo: (d['memo'] as String?) ?? '',
      accountId: d['account_id'] as String?,
      sourceMessage: (d['source_message'] as String?) ?? '',
    );
    final saved = await Navigator.push(
      context,
      MaterialPageRoute<bool>(builder: (_) => TransactionEditorPage(prefill: prefill), fullscreenDialog: true),
    );
    // 다시 입력해 저장했으면 이 기록은 할 일을 다 했다.
    if (saved == true) await ref.read(repositoryProvider).deleteRejectedUpload(item.id);
  }
}

/// 서버 오류 코드를 사용자가 알아들을 이유로.
String reasonOf(String code) => switch (code) {
      '42501' => '권한이 없습니다. 이 가계부에서 나갔거나, 역할이 바뀌었거나, 다른 사람의 개인 계좌일 수 있습니다.',
      '23503' => '연결된 계좌나 분류가 서버에서 지워졌습니다.',
      '23505' => '서버에 같은 항목이 이미 있습니다.',
      'P0001' => '서버 규칙이 이 변경을 막았습니다.',
      _ when code.startsWith('23') => '서버 규칙에 맞지 않는 값입니다.',
      _ when code.startsWith('22') => '서버가 받을 수 없는 값입니다. 앱을 최신 버전으로 업데이트해 주세요.',
      _ => '서버가 받지 않았습니다.',
    };
