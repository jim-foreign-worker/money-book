import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../../core/reconcile/merchant_rule.dart';
import '../../l10n/tr.dart';
import '../../ui/components.dart';
import 'reconcile_report.dart';

/// 가맹점 분류 사전 편집. 새 가맹점은 계속 생기므로 사용자가 고칠 수 있게 둔다. Swift MerchantRulesView 이식.
class MerchantRulesPage extends StatefulWidget {
  const MerchantRulesPage({super.key});

  @override
  State<MerchantRulesPage> createState() => _MerchantRulesPageState();
}

class _MerchantRulesPageState extends State<MerchantRulesPage> {
  List<MerchantRule>? _rules;

  @override
  void initState() {
    super.initState();
    MerchantRuleStore.load().then((rules) {
      if (mounted) setState(() => _rules = [...rules]);
    });
  }

  void _persist() {
    final rules = _rules;
    if (rules != null) MerchantRuleStore.save(rules);
  }

  Future<void> _edit(MerchantRule? rule) async {
    final updated = await showDialog<MerchantRule>(
      context: context,
      builder: (_) => _MerchantRuleEditor(rule: rule ?? MerchantRule(pattern: '', category: '', isCompanyExpenseCandidate: false)),
    );
    if (updated == null || !mounted) return;
    setState(() {
      final rules = _rules!;
      final index = rules.indexWhere((r) => r.id == updated.id);
      if (index >= 0) {
        rules[index] = updated;
      } else {
        rules.insert(0, updated);
      }
    });
    _persist();
  }

  @override
  Widget build(BuildContext context) {
    final rules = _rules;
    final outline = Theme.of(context).colorScheme.outline;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, '가맹점 분류 사전')),
        actions: [IconButton(icon: const Icon(Icons.add), tooltip: tr(context, '추가'), onPressed: rules == null ? null : () => _edit(null))],
      ),
      body: rules == null
          ? const Center(child: CircularProgressIndicator())
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: CustomScrollView(slivers: [
                  SliverReorderableList(
                    itemCount: rules.length,
                    onReorderItem: (from, to) {
                      setState(() => rules.insert(to, rules.removeAt(from)));
                      _persist();
                    },
                    itemBuilder: (context, i) {
                      final rule = rules[i];
                      return Dismissible(
                          key: ValueKey(rule.id),
                          direction: DismissDirection.endToStart,
                          background: Container(
                            color: Colors.red,
                            alignment: AlignmentDirectional.centerEnd,
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            child: const Icon(Icons.delete, color: Colors.white),
                          ),
                          onDismissed: (_) {
                            HapticFeedback.mediumImpact();
                            setState(() => rules.removeAt(i));
                            _persist();
                            // 이미 저장에서 뺐다. 되돌리면 같은 자리에 다시 넣어 저장한다.
                            showUndoMessage(context, tr(context, '삭제했습니다'), onCommit: () {}, onUndo: () {
                              if (!mounted || _rules != rules) return;
                              setState(() => rules.insert(i.clamp(0, rules.length), rule));
                              _persist();
                            });
                          },
                          child: Material(
                            type: MaterialType.transparency,
                            child: ListTile(
                              title: Text(rule.pattern, style: const TextStyle(fontFamily: 'monospace', fontSize: 14)),
                              subtitle: Text(
                                rule.category + (rule.isCompanyExpenseCandidate ? ' · ${tr(context, '경비 후보')}' : ''),
                                style: TextStyle(color: outline),
                              ),
                              onTap: () => _edit(rule),
                              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                                IconButton(
                                  icon: const Icon(Icons.delete_outline),
                                  tooltip: tr(context, '삭제'),
                                  onPressed: () {
                                    setState(() => rules.removeAt(i));
                                    _persist();
                                  },
                                ),
                                ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle)),
                              ]),
                            ),
                          ),
                      );
                    },
                  ),
                  SliverList.list(children: [
                    SectionFooter(tr(context, "위에서부터 처음 맞는 줄을 씁니다. '+'로 이으면 모두 들어 있어야 맞습니다(예: MOCA.,CORP + TID 31000010).")),
                    ListTile(
                      title: Text(tr(context, '기본값으로 되돌리기'), style: const TextStyle(color: Colors.red)),
                      onTap: () {
                        setState(() => _rules = [...MerchantRule.defaults]);
                        _persist();
                      },
                    ),
                    const SizedBox(height: 24),
                  ]),
                ]),
              ),
            ),
    );
  }
}

class _MerchantRuleEditor extends StatefulWidget {
  const _MerchantRuleEditor({required this.rule});

  final MerchantRule rule;

  @override
  State<_MerchantRuleEditor> createState() => _MerchantRuleEditorState();
}

class _MerchantRuleEditorState extends State<_MerchantRuleEditor> {
  late final _pattern = TextEditingController(text: widget.rule.pattern);
  late final _category = TextEditingController(text: widget.rule.category);
  late bool _company = widget.rule.isCompanyExpenseCandidate;

  @override
  void dispose() {
    _pattern.dispose();
    _category.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canSave = _pattern.text.trim().isNotEmpty;
    return AlertDialog(
      title: Text(tr(context, '가맹점 규칙')),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: _pattern,
              autofocus: widget.rule.pattern.isEmpty,
              decoration: InputDecoration(labelText: tr(context, '패턴 (은행 상세내용에 들어 있는 글자)')),
              onChanged: (_) => setState(() {}),
            ),
            TextField(controller: _category, decoration: InputDecoration(labelText: tr(context, '분류 이름'))),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr(context, '회사 경비 후보 (교통·식대 등)')),
              value: _company,
              onChanged: (v) => setState(() => _company = v),
            ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr(context, '취소'))),
        TextButton(
          onPressed: canSave
              ? () => Navigator.pop(
                    context,
                    MerchantRule(id: widget.rule.id, pattern: _pattern.text, category: _category.text, isCompanyExpenseCandidate: _company),
                  )
              : null,
          child: Text(tr(context, '저장')),
        ),
      ],
    );
  }
}
