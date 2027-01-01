import 'package:material_ui/material_ui.dart';

import '../../data/ledger_snapshot.dart';
import '../../core/records.dart';
import '../../l10n/tr.dart';

/// 처음 만들어 주는 분류의 그림. 직접 만든 분류는 이름의 첫 글자를 보여 준다.
const _icons = <String, IconData>{
  '식비': Icons.restaurant,
  '교통/차량': Icons.directions_bus,
  '문화생활': Icons.theaters,
  '간식비': Icons.local_cafe,
  '패션/미용': Icons.checkroom,
  '생활용품': Icons.shopping_basket,
  '주거/통신': Icons.home,
  '건강': Icons.medical_services,
  '교육': Icons.school,
  '경조사/회비': Icons.celebration,
  '부모님': Icons.elderly,
  '기타': Icons.more_horiz,
  '공과금': Icons.receipt_long,
  '회사환급': Icons.assignment_return,
  '세금': Icons.account_balance,
  '기부금': Icons.volunteer_activism,
  '회사 관련': Icons.business_center,
  '친목': Icons.groups,
  '선물': Icons.card_giftcard,
  '월급': Icons.payments,
  '부수입': Icons.work,
  '용돈': Icons.savings,
  '상여': Icons.emoji_events,
  '금융소득': Icons.trending_up,
  '환급금': Icons.undo,
  '축의금': Icons.redeem,
};

Map<String, IconData>? _byName;

/// 기본 분류는 처음 쓸 때의 언어로 만들어지므로 모든 언어의 이름으로 찾는다.
IconData? categoryIcon(String name) {
  final table = _byName ??= {
    for (final MapEntry(key: ko, value: icon) in _icons.entries)
      for (final lang in Tr.languages) Tr.translate(lang, ko).trim().toLowerCase(): icon,
  };
  return table[name.trim().toLowerCase()];
}

/// 분류를 칸으로 늘어놓고 한 번에 고른다. 고른 분류에 소분류가 있으면 아래에 이어서 보여 준다.
class CategoryGrid extends StatelessWidget {
  const CategoryGrid({super.key, required this.snap, required this.kind, required this.value, required this.onChanged, required this.onManage});

  final LedgerSnapshot snap;
  final TransactionKind kind;
  final String? value;

  /// 고른 것을 다시 누르면 null(미분류).
  final ValueChanged<String?> onChanged;
  final VoidCallback onManage;

  static const _palette = <MaterialColor>[
    Colors.red, Colors.pink, Colors.purple, Colors.indigo, Colors.blue, Colors.teal, Colors.green, Colors.orange, Colors.brown,
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final tops = [for (final c in snap.categories) if (c.parentId == null && c.kind == kind) c];
    final chosen = snap.categoryById[value];
    final topId = chosen?.parentId ?? chosen?.id;
    final children = [for (final c in snap.categories) if (topId != null && c.parentId == topId) c];
    final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
    final shade = theme.brightness == Brightness.dark ? 300 : 600;

    Widget tile({required Key key, required String name, required Widget picture, required bool selected, required VoidCallback onTap}) => Semantics(
          button: true,
          selected: selected,
          child: Material(
            color: selected ? scheme.primaryContainer : scheme.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(color: selected ? scheme.primary : scheme.outlineVariant, width: selected ? 2 : 1),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: key,
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
                child: Column(children: [
                  SizedBox(height: 26, child: Center(child: ExcludeSemantics(child: picture))),
                  Expanded(
                    child: Center(
                      child: Text(
                        name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 12, height: 1.2, color: selected ? scheme.onPrimaryContainer : scheme.onSurface),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      LayoutBuilder(
        builder: (context, box) => GridView(
          shrinkWrap: true,
          primary: false,
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: (box.maxWidth / (82 * scale)).floor().clamp(2, 7),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            mainAxisExtent: 40 + 12 * 1.2 * 2 * scale + 6,
          ),
          children: [
            for (final (i, c) in tops.indexed)
              tile(
                key: ValueKey('category.${c.id}'),
                name: c.name,
                picture: switch (categoryIcon(c.name)) {
                  final icon? => Icon(icon, size: 24, color: _palette[i % _palette.length][shade]),
                  null => Text(
                      c.name.trim().isEmpty ? '·' : c.name.trim().characters.first.toUpperCase(),
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(fontSize: 19, height: 1.2, fontWeight: FontWeight.w700, color: _palette[i % _palette.length][shade]),
                    ),
                },
                selected: c.id == topId,
                onTap: () => onChanged(c.id == value ? null : c.id),
              ),
            tile(
              key: const Key('category.manage'),
              name: tr(context, '분류 관리'),
              picture: Icon(Icons.tune, size: 24, color: scheme.onSurfaceVariant),
              selected: false,
              onTap: onManage,
            ),
          ],
        ),
      ),
      if (children.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(spacing: 8, children: [
            for (final c in children)
              ChoiceChip(
                key: ValueKey('category.${c.id}'),
                label: Text(c.name),
                selected: c.id == value,
                onSelected: (on) => onChanged(on ? c.id : topId),
              ),
          ]),
        ),
    ]);
  }
}
