import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/records.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../l10n/tr.dart';
import '../../ui/components.dart';
import 'settings_common.dart';

enum _RowAction { rename, addChild, delete }

/// 수입·지출 분류 관리: 추가 · 이름 변경 · 삭제 · 순서 바꾸기 · 소분류. Swift CategoriesView 대응.
class CategoriesPage extends ConsumerStatefulWidget {
  const CategoriesPage({super.key});

  @override
  ConsumerState<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends ConsumerState<CategoriesPage> {
  TransactionKind _kind = TransactionKind.expense;

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(categoriesProvider);
    final usage = ref.watch(categoryUsageProvider).value ?? const <String, int>{};
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, '분류 관리'))),
      body: SettingsBody(
        child: asyncView(categories, (all) {
          final tops = all.where((c) => c.parentId == null && c.kind == _kind).toList()
            ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
          List<Category> childrenOf(Category top) =>
              all.where((c) => c.parentId == top.id).toList()..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
          int count(Category c) => (usage[c.id] ?? 0) + childrenOf(c).fold(0, (s, ch) => s + (usage[ch.id] ?? 0));

          return CustomScrollView(slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: SegmentedButton<TransactionKind>(
                  segments: [
                    ButtonSegment(value: TransactionKind.expense, label: Text(tr(context, '지출'))),
                    ButtonSegment(value: TransactionKind.income, label: Text(tr(context, '수입'))),
                  ],
                  selected: {_kind},
                  onSelectionChanged: (s) => setState(() => _kind = s.first),
                ),
              ),
            ),
            SliverReorderableList(
              itemCount: tops.length,
              onReorderItem: (from, to) {
                final ordered = [...tops];
                ordered.insert(to, ordered.removeAt(from));
                ref.read(repositoryProvider).reorderCategories(ordered.map((c) => c.id).toList());
              },
              itemBuilder: (context, index) {
                final top = tops[index];
                return Material(
                  key: ValueKey(top.id),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    _row(top, count(top), dragIndex: index, hasChildren: childrenOf(top).isNotEmpty),
                    for (final child in childrenOf(top)) _row(child, usage[child.id] ?? 0, indent: true),
                  ]),
                );
              },
            ),
            SliverToBoxAdapter(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                ListTile(
                  leading: const Icon(Icons.add),
                  title: Text(tr(context, '%@ 분류 추가', [kindTitle(context, _kind)])),
                  onTap: () => _add(null),
                ),
                SectionFooter(tr(context,
                    "눌러서 이름을 바꾸고, 길게 누르면(Mac은 오른쪽 클릭) 소분류 추가·삭제를 할 수 있습니다. 분류를 지워도 거래는 지워지지 않고 '미분류'가 됩니다.")),
              ]),
            ),
          ]);
        }),
      ),
    );
  }

  Widget _row(Category item, int count, {int? dragIndex, bool indent = false, bool hasChildren = false}) {
    final theme = Theme.of(context);
    final menuKey = GlobalKey<PopupMenuButtonState<_RowAction>>();
    return GestureDetector(
      onLongPress: () => menuKey.currentState?.showButtonMenu(),
      onSecondaryTap: () => menuKey.currentState?.showButtonMenu(),
      child: ListTile(
        contentPadding: EdgeInsets.only(left: indent ? 40 : 16, right: 8),
        title: Text(item.name),
        onTap: () => _rename(item),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (count > 0)
            Text(tr(context, '%lld건', [count]), style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline)),
          PopupMenuButton<_RowAction>(
            key: menuKey,
            onSelected: (a) => switch (a) {
              _RowAction.rename => _rename(item),
              _RowAction.addChild => _add(item),
              _RowAction.delete => _delete(item, count),
            },
            itemBuilder: (c) => [
              PopupMenuItem(value: _RowAction.rename, child: ListTile(leading: const Icon(Icons.edit), title: Text(tr(c, '이름 변경')))),
              if (item.parentId == null)
                PopupMenuItem(value: _RowAction.addChild, child: ListTile(leading: const Icon(Icons.add), title: Text(tr(c, '소분류 추가')))),
              PopupMenuItem(
                value: _RowAction.delete,
                child: ListTile(
                  leading: const Icon(Icons.delete_outline, color: Colors.red),
                  title: Text(tr(c, '삭제'), style: const TextStyle(color: Colors.red)),
                ),
              ),
            ],
          ),
          if (dragIndex != null)
            ReorderableDragStartListener(index: dragIndex, child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.drag_handle)))
          else
            const SizedBox(width: 40),
        ]),
      ),
    );
  }

  Future<void> _rename(Category item) async {
    final name = await askName(context, title: tr(context, '이름 변경'), initial: item.name);
    if (name == null) return;
    await ref.read(repositoryProvider).saveCategory(id: item.id, name: name, kind: item.kind, parentId: item.parentId);
  }

  Future<void> _add(Category? parent) async {
    final title = parent == null
        ? tr(context, '%@ 분류 추가', [kindTitle(context, _kind)])
        : tr(context, "'%@' 소분류 추가", [parent.name]);
    final name = await askName(context, title: title);
    if (name == null) return;
    await ref.read(repositoryProvider).saveCategory(name: name, kind: parent?.kind ?? _kind, parentId: parent?.id);
  }

  Future<void> _delete(Category item, int count) async {
    final ok = await confirmDialog(
      context,
      title: tr(context, "'%@' 삭제", [item.name]),
      message: count == 0 ? tr(context, '이 분류를 삭제합니다.') : tr(context, '이 분류를 쓰는 거래 %lld건은 지워지지 않고 미분류가 됩니다.', [count]),
      confirm: tr(context, '삭제'),
      destructive: true,
    );
    // 소분류·예산도 함께 지우고, 그 거래·고정 지출은 미분류가 된다(repository.deleteCategory).
    if (ok) await ref.read(repositoryProvider).deleteCategory(item.id);
  }
}
