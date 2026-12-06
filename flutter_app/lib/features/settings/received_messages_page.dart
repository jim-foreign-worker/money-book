import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../l10n/tr.dart';
import '../../ui/components.dart';
import '../transactions/transaction_editor.dart';
import 'settings_common.dart';

/// 문자로 기록한 거래와 그 원문. Swift ReceivedMessagesView 대응.
class ReceivedMessagesPage extends ConsumerWidget {
  const ReceivedMessagesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(messageTransactionsProvider);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, '받은 문자'))),
      body: SettingsBody(
        child: SnapshotBuilder(
          builder: (context, snap) => asyncView(items, (list) {
            if (list.isEmpty) {
              return EmptyState(
                icon: Icons.message_outlined,
                title: tr(context, '받은 문자가 없습니다'),
                description: tr(context, '문자 붙여넣기나 단축어 자동화로 기록하면 여기에 원문이 남습니다.'),
              );
            }
            // Swift 와 같이 최근에 기록한 것부터.
            final sorted = [...list]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
            return ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: sorted.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final item = sorted[i];
                return InkWell(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<bool>(builder: (_) => TransactionEditorPage(item: item), fullscreenDialog: true),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SettingsTxnRow(item: item, snap: snap),
                        const SizedBox(height: 6),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: SelectableText(
                            item.sourceMessage,
                            maxLines: 4,
                            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          formatCreatedAt(context, item.createdAt),
                          style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.outline),
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          }),
        ),
      ),
    );
  }
}
