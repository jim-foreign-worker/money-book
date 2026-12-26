import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/local_day.dart';
import '../../core/money.dart';
import '../../core/records.dart';
import '../../data/ledger_snapshot.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../l10n/tr.dart';
import '../../ui/components.dart';

// 설정 화면들이 같이 쓰는 쿼리·위젯. (공유 파일을 고치지 않으려고 이 폴더 안에 둔다.)

/// 분류별 거래 수(분류 id → 건수). 분류 관리의 'n건' 표시와 삭제 안내에 쓴다.
final categoryUsageProvider = StreamProvider<Map<String, int>>((ref) {
  final repo = ref.watch(repositoryProvider);
  return repo.db
      .watch(
        'SELECT category_id, COUNT(*) AS n FROM transactions WHERE household_id = ? AND category_id IS NOT NULL GROUP BY category_id',
        parameters: [repo.householdId],
      )
      .map((rs) => {for (final r in rs) r['category_id'] as String: r['n'] as int? ?? 0});
});

/// 한 달 거래(예산 사용액 계산용).
final monthTransactionsProvider = StreamProvider.family<List<Txn>, YearMonth>((ref, month) {
  final repo = ref.watch(repositoryProvider);
  return repo.watchTransactions(month.firstDay, month.lastDay);
});

/// '지출' / '수입' / '이체' (번역).
String kindTitle(BuildContext context, TransactionKind kind) => tr(context, kind.title);

/// 데스크톱처럼 넓은 화면에서 목록이 너무 길게 늘어나지 않게 가운데 폭을 제한한다.
class SettingsBody extends StatelessWidget {
  const SettingsBody({super.key, required this.child, this.maxWidth = 720});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child),
      );
}

/// 이름 입력 대화상자. 취소하면 null, 저장하면 앞뒤 공백을 뺀 이름(빈 문자열이면 null).
Future<String?> askName(BuildContext context, {required String title, String initial = ''}) async {
  final controller = TextEditingController(text: initial);
  final result = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: InputDecoration(labelText: tr(c, '이름')),
        onSubmitted: (v) => Navigator.pop(c, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: Text(tr(c, '취소'))),
        TextButton(onPressed: () => Navigator.pop(c, controller.text), child: Text(tr(c, '저장'))),
      ],
    ),
  );
  controller.dispose();
  final name = result?.trim();
  return (name == null || name.isEmpty) ? null : name;
}

/// 빈 목록 안내(아이콘 + 제목 + 설명). Swift ContentUnavailableView 대응.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.description});

  final IconData icon;
  final String title;
  final String? description;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 48, color: theme.colorScheme.outline),
          const SizedBox(height: 12),
          Text(title, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
          if (description != null) ...[
            const SizedBox(height: 6),
            Text(description!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline), textAlign: TextAlign.center),
          ],
        ]),
      ),
    );
  }
}

/// 거래 한 줄(받은 문자 목록용). 제목 = 내용 또는 분류, 부제 = 날짜 · 분류 · 계좌.
class SettingsTxnRow extends StatelessWidget {
  const SettingsTxnRow({super.key, required this.item, required this.snap});

  final Txn item;
  final LedgerSnapshot snap;

  @override
  Widget build(BuildContext context) {
    final category = snap.categoryLabel(item.categoryId) ?? tr(context, '미분류');
    final title = item.content.isEmpty ? category : item.content;
    final account = snap.accountById[item.accountId]?.name ?? tr(context, '계좌 없음');
    final theme = Theme.of(context);
    return Row(children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Flexible(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis)),
            if (item.pendingCancelMessage.isNotEmpty) ...[
              const SizedBox(width: 4),
              Tooltip(message: tr(context, '확인할 승인 취소'), child: const Icon(Icons.feedback_outlined, size: 14, color: Colors.orange)),
            ],
            if (item.refundPending) ...[
              const SizedBox(width: 4),
              Tooltip(message: tr(context, '환급 예정'), child: const Icon(Icons.currency_exchange, size: 14, color: Colors.teal)),
            ],
          ]),
          Text(
            '${dayTitle(context, item.day)} · $category · $account',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
          ),
        ]),
      ),
      const SizedBox(width: 8),
      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
        AmountText(Money(item.amount, snap.currencyOf(item)), kind: item.kind),
        if (item.original != null) ForeignAmountText(item: item),
      ]),
    ]);
  }
}

/// 해외 결제의 외화 금액(금액 아래 작은 글씨). 청구 전이면 "$50.00 · 청구 전".
class ForeignAmountText extends StatelessWidget {
  const ForeignAmountText({super.key, required this.item});

  final Txn item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      [formatMoney(context, item.original!), if (item.billingPending) tr(context, '청구 전')].join(' · '),
      style: theme.textTheme.bodySmall?.copyWith(color: item.billingPending ? Colors.indigo : theme.colorScheme.outline),
    );
  }
}

/// 저장 시각(ISO, UTC) → 기기 시간대의 "2026. 12. 5. 오후 3:20".
String formatCreatedAt(BuildContext context, String iso) {
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return iso;
  return DateFormat.yMMMd(localeOf(context)).add_jm().format(parsed.toLocal());
}
