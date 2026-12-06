import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/message_matching.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../l10n/tr.dart';
import '../../ui/components.dart';
import 'settings_common.dart';

/// 단축어 자동화로 받은 승인 취소 문자 중 아직 확인하지 않은 것. Swift PendingCancellationsView 대응.
/// 문자는 누구나 보낼 수 있으므로, 사용자가 원래 거래와 문자를 보고 직접 지울지 정한다.
class PendingCancellationsPage extends ConsumerWidget {
  const PendingCancellationsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(pendingCancellationsProvider);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, '확인할 승인 취소')),
        actions: [TextButton(onPressed: () => Navigator.of(context).maybePop(), child: Text(tr(context, '완료')))],
      ),
      body: SettingsBody(
        child: Column(children: [
          Expanded(
            child: SnapshotBuilder(
              builder: (context, snap) => asyncView(pending, (list) {
                if (list.isEmpty) {
                  return Center(child: Text(tr(context, '확인할 승인 취소가 없습니다'), style: TextStyle(color: theme.colorScheme.outline)));
                }
                return ListView(padding: const EdgeInsets.all(12), children: [
                  for (final item in list)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          _labeled(context, tr(context, '원래 거래'), _describe(context, item, snap.accountById[item.accountId],
                              snap.categoryById[item.categoryId]?.name)),
                          if (snap.accountById[item.accountId]?.name case final account?)
                            _labeled(context, tr(context, '계좌'), account),
                          const SizedBox(height: 8),
                          Text(tr(context, '받은 승인 취소 문자'), style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline)),
                          const SizedBox(height: 4),
                          SelectableText(item.pendingCancelMessage, style: theme.textTheme.bodyMedium),
                          const SizedBox(height: 8),
                          Row(children: [
                            TextButton(
                              style: TextButton.styleFrom(foregroundColor: Colors.red),
                              onPressed: () async => (await MessageMatching.load()).confirmPendingCancellation(ref.read(repositoryProvider), item),
                              child: Text(tr(context, '원래 거래 지우기')),
                            ),
                            const Spacer(),
                            TextButton(
                              onPressed: () async => (await MessageMatching.load()).dismissPendingCancellation(ref.read(repositoryProvider), item),
                              child: Text(tr(context, '무시')),
                            ),
                          ]),
                        ]),
                      ),
                    ),
                ]);
              }),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                tr(context, "내가 쓴 카드의 실제 취소 문자인지 확인하세요. 모르는 번호에서 온 문자라면 '무시'를 누르세요."),
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  /// "12월 5일 (금) · 김밥천국 ₩8,500". 내용이 없으면 분류 이름, 그것도 없으면 '미분류'.
  String _describe(BuildContext context, Txn item, Account? account, String? categoryName) {
    final text = MessageMatching.describe(item,
        fallbackName: categoryName ?? tr(context, '미분류'), account: account, locale: localeOf(context));
    return '${dayTitle(context, item.day)} · $text';
  }

  Widget _labeled(BuildContext context, String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label),
          const SizedBox(width: 12),
          Expanded(
            child: Text(value, textAlign: TextAlign.end, style: TextStyle(color: Theme.of(context).colorScheme.outline)),
          ),
        ]),
      );
}
