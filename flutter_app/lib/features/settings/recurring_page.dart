import 'package:decimal/decimal.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ledger/monthly_schedule.dart';
import '../../core/local_day.dart';
import '../../core/money.dart';
import '../../core/records.dart';
import '../../data/ledger_snapshot.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repository.dart';
import '../../l10n/tr.dart';
import '../../ui/components.dart';
import '../../ui/amount_input.dart';
import 'settings_common.dart';

extension on RecurringRule {
  MonthlySchedule get schedule => MonthlySchedule(
        dayOfMonth: dayOfMonth,
        start: LocalDay.fromDayNumber(startDayNumber),
        end: endDayNumber == null ? null : LocalDay.fromDayNumber(endDayNumber!),
      );
}

/// 고정 지출 저장 도우미(공유 저장소를 고치지 않으려고 여기 둔다).
extension RecurringPageRepository on LedgerRepository {
  Future<void> setRecurringLastGenerated(String ruleId, int dayNumber) => db.execute(
      'UPDATE recurring_rules SET last_generated_day_number = ? WHERE id = ?', [dayNumber, ruleId]);

  Future<void> setTransactionRecurringKey(String transactionId, String key) =>
      db.execute('UPDATE transactions SET recurring_key = ? WHERE id = ?', [key, transactionId]);
}

/// 고정 지출·수입 목록(보험료, 월세, 통신비, 월급 등). Swift RecurringRulesView 대응.
class RecurringRulesPage extends ConsumerStatefulWidget {
  const RecurringRulesPage({super.key});

  @override
  ConsumerState<RecurringRulesPage> createState() => _RecurringRulesPageState();
}

class _RecurringRulesPageState extends ConsumerState<RecurringRulesPage> {
  /// 밀어서 지운 규칙: 되돌리기 시간 동안 숨겨 둔다(Dismissible 은 목록에서 바로 빠져야 한다).
  final _hidden = <String>{};

  /// 바로 숨기고 4초 동안 되돌릴 수 있게 한 뒤 실제로 지운다.
  void _dismiss(RecurringRule rule) {
    HapticFeedback.mediumImpact();
    setState(() => _hidden.add(rule.id));
    final repo = ref.read(repositoryProvider);
    showUndoMessage(
      context,
      tr(context, '삭제했습니다'),
      onUndo: () {
        if (mounted) setState(() => _hidden.remove(rule.id));
      },
      onCommit: () => repo.deleteRecurringRule(rule.id).catchError((Object _) {
        HapticFeedback.heavyImpact();
        if (mounted) setState(() => _hidden.remove(rule.id));
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rules = ref.watch(recurringRulesProvider);
    void open(RecurringRule? rule) =>
        Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RecurringRuleEditorPage(rule: rule)));
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, '고정 지출·수입')),
        actions: [IconButton(tooltip: tr(context, '추가'), icon: const Icon(Icons.add), onPressed: () => open(null))],
      ),
      body: SettingsBody(
        child: SnapshotBuilder(
          builder: (context, snap) => asyncView(rules, (list) {
            if (list.isEmpty) {
              return EmptyState(
                icon: Icons.repeat,
                title: tr(context, '고정 지출이 없습니다'),
                description: tr(context, '보험료·월세·통신비처럼 매달 나가는 돈을 등록하세요.'),
              );
            }
            final today = LocalDay.today();
            return ListView(children: [
              for (final rule in list.where((r) => !_hidden.contains(r.id)))
                Dismissible(
                  key: ValueKey(rule.id),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    color: Colors.red,
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: const Icon(Icons.delete, color: Colors.white),
                  ),
                  onDismissed: (_) => _dismiss(rule),
                  child: Opacity(
                    opacity: rule.isActive ? 1 : 0.5,
                    child: ListTile(
                      title: Text(rule.content.isEmpty ? (snap.categoryById[rule.categoryId]?.name ?? tr(context, '고정 지출')) : rule.content),
                      subtitle: Text(_subtitle(context, snap, rule, today)),
                      trailing: AmountText(Money(rule.amount, snap.accountById[rule.accountId]?.currency ?? snap.baseCurrency), kind: rule.kind),
                      onTap: () => open(rule),
                    ),
                  ),
                ),
              SectionFooter(tr(context,
                  '매월 정한 날이 되면 거래가 자동으로 기록됩니다. 앱을 며칠 안 열었다면 다음에 열 때 밀린 달까지 채웁니다. 규칙을 지워도 이미 기록된 거래는 남습니다.')),
            ]);
          }),
        ),
      ),
    );
  }

  String _subtitle(BuildContext context, LedgerSnapshot snap, RecurringRule rule, LocalDay today) {
    final account = snap.accountById[rule.accountId]?.name ?? tr(context, '계좌 없음');
    if (!rule.isActive) return tr(context, '매월 %lld일 · %@ · 중지됨', [rule.dayOfMonth, account]);
    final next = rule.schedule.nextOccurrence(onOrAfter: today.addingDays(1))?.iso ?? tr(context, '종료');
    return tr(context, '매월 %lld일 · %@ · 다음 %@', [rule.dayOfMonth, account, next]);
  }
}

/// 고정 지출 추가·수정. Swift RecurringRuleEditorView 대응.
/// 거래로 반복을 만들 때: 그 거래가 차지하는 그달 회차와, 다음 생성의 기준(이미 만든 것으로 칠 마지막 날).
/// 기록일이 거래일보다 뒤여도(5일 거래 → 매월 25일) 그달 회차를 다시 만들지 않도록 둘 중 늦은 날을 기준으로 한다.
({LocalDay occurrence, LocalDay last}) templateOccurrence(
    {required int dayOfMonth, required LocalDay start, required LocalDay templateDay}) {
  final occurrence = MonthlySchedule(dayOfMonth: dayOfMonth, start: start).dayIn(templateDay.yearMonth);
  return (occurrence: occurrence, last: occurrence > templateDay ? occurrence : templateDay);
}

/// [template] 은 거래 입력 화면에서 '매월 반복'으로 만들 때 미리 채울 거래(방금 저장한 것)다.
class RecurringRuleEditorPage extends ConsumerStatefulWidget {
  const RecurringRuleEditorPage({super.key, this.rule, this.template});

  final RecurringRule? rule;
  final Txn? template;

  @override
  ConsumerState<RecurringRuleEditorPage> createState() => _RecurringRuleEditorPageState();
}

class _RecurringRuleEditorPageState extends ConsumerState<RecurringRuleEditorPage> {
  TransactionKind _kind = TransactionKind.expense;
  final _content = TextEditingController();
  final _amount = TextEditingController();
  int _dayOfMonth = LocalDay.today().day;
  LocalDay _start = LocalDay.today();
  bool _hasEnd = false;
  LocalDay _end = LocalDay.today();
  String? _accountId;
  String? _categoryId;
  String _memo = '';
  bool _isActive = true;
  bool _recordThisMonth = true;
  bool _defaultAccountChosen = false;
  bool _saving = false;

  /// 처음 보여 줄 금액. 앱 언어의 천 단위 기호로 채운다(언어는 initState 에서 읽을 수 없다).
  Decimal? _initialAmount;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final v = _initialAmount;
    if (v == null) return;
    _initialAmount = null;
    _amount.text = AmountSeparators.of(context).format(v);
  }

  @override
  void initState() {
    super.initState();
    final rule = widget.rule, template = widget.template;
    if (rule != null) {
      _kind = rule.kind;
      _content.text = rule.content;
      _initialAmount = rule.amount;
      _dayOfMonth = rule.dayOfMonth;
      _start = LocalDay.fromDayNumber(rule.startDayNumber);
      _hasEnd = rule.endDayNumber != null;
      _end = rule.endDayNumber == null ? LocalDay.today() : LocalDay.fromDayNumber(rule.endDayNumber!);
      _accountId = rule.accountId;
      _categoryId = rule.categoryId;
      _memo = rule.memo;
      _isActive = rule.isActive;
      _defaultAccountChosen = true;
    } else if (template != null) {
      _kind = template.kind == TransactionKind.income ? TransactionKind.income : TransactionKind.expense;
      _content.text = template.content;
      _initialAmount = template.amount;
      _dayOfMonth = template.day.day;
      _start = template.day;
      _accountId = template.accountId;
      _categoryId = template.categoryId;
      _memo = template.memo;
      _defaultAccountChosen = true;
    }
    _amount.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _content.dispose();
    _amount.dispose();
    super.dispose();
  }

  Decimal? get _amountValue => AmountSeparators.of(context).parse(_amount.text)?.abs();
  bool get _isValid => (_amountValue ?? Decimal.zero) > Decimal.zero && _accountId != null;

  /// 시작 달의 기록일이 이미 지났는지(지났으면 이번 달 것을 바로 기록할지 묻는다).
  bool get _startMonthDayPassed {
    final first = MonthlySchedule(dayOfMonth: _dayOfMonth, start: _start).dayIn(_start.yearMonth);
    return first < _start && _start.yearMonth == LocalDay.today().yearMonth;
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.rule == null;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, isNew ? '고정 지출 추가' : '고정 지출 수정')),
        actions: [
          TextButton(onPressed: _isValid && !_saving ? _save : null, child: Text(tr(context, '저장'))),
        ],
      ),
      body: SettingsBody(
        maxWidth: 560,
        child: SnapshotBuilder(builder: (context, snap) {
          final accounts = snap.accounts.where((a) => !a.isHidden || a.id == _accountId).toList();
          if (!_defaultAccountChosen) {
            _defaultAccountChosen = true;
            _accountId = snap.accounts.where((a) => !a.isHidden).firstOrNull?.id;
          }
          final categories = snap.categories.where((c) => c.parentId == null && c.kind == _kind).toList()
            ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
          final currency = snap.accountById[_accountId]?.currency;
          return ListView(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12), children: [
            SegmentedButton<TransactionKind>(
              segments: [
                ButtonSegment(value: TransactionKind.expense, label: Text(tr(context, '지출'))),
                ButtonSegment(value: TransactionKind.income, label: Text(tr(context, '수입'))),
              ],
              selected: {_kind},
              onSelectionChanged: (s) => setState(() {
                _kind = s.first;
                if (snap.categoryById[_categoryId]?.kind != _kind) _categoryId = null;
              }),
            ),
            const SizedBox(height: 12),
            TextField(controller: _content, decoration: InputDecoration(labelText: tr(context, '내용 (예: 실손보험료)'))),
            const SizedBox(height: 12),
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [AmountInputFormatter(AmountSeparators.of(context))],
              decoration: InputDecoration(labelText: tr(context, '금액'), suffixText: currency?.code),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _dayOfMonth,
              decoration: InputDecoration(labelText: tr(context, '매월')),
              items: [for (var d = 1; d <= 31; d++) DropdownMenuItem(value: d, child: Text(tr(context, '%lld일', [d])))],
              onChanged: (d) => setState(() => _dayOfMonth = d ?? _dayOfMonth),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              key: ValueKey('account-$_accountId'),
              initialValue: _accountId,
              decoration: InputDecoration(labelText: tr(context, '계좌')),
              items: [
                DropdownMenuItem<String?>(value: null, child: Text(tr(context, '선택'))),
                for (final a in accounts) DropdownMenuItem<String?>(value: a.id, child: Text('${a.name} (${a.currency.code})')),
              ],
              onChanged: (v) => setState(() => _accountId = v),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              key: ValueKey('category-$_kind-$_categoryId'),
              initialValue: categories.any((c) => c.id == _categoryId) ? _categoryId : null,
              decoration: InputDecoration(labelText: tr(context, '분류')),
              items: [
                DropdownMenuItem<String?>(value: null, child: Text(tr(context, '미분류'))),
                for (final c in categories) DropdownMenuItem<String?>(value: c.id, child: Text(c.name)),
              ],
              onChanged: (v) => setState(() => _categoryId = v),
            ),
            if (_dayOfMonth > 28) SectionFooter(tr(context, '그 달에 %lld일이 없으면 마지막 날에 기록합니다.', [_dayOfMonth])),
            const Divider(height: 32),
            _dateTile(tr(context, '시작'), _start, (d) => setState(() => _start = d)),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr(context, '종료일')),
              value: _hasEnd,
              onChanged: (v) => setState(() => _hasEnd = v),
            ),
            if (_hasEnd) _dateTile(tr(context, '종료'), _end, (d) => setState(() => _end = d)),
            if (!isNew)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr(context, '사용')),
                value: _isActive,
                onChanged: (v) => setState(() => _isActive = v),
              ),
            if (isNew && widget.template == null && _startMonthDayPassed)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr(context, '이번 달 것도 지금 기록')),
                value: _recordThisMonth,
                onChanged: (v) => setState(() => _recordThisMonth = v),
              ),
            if (!isNew) ...[
              const Divider(height: 32),
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: Colors.red, alignment: Alignment.centerLeft),
                icon: const Icon(Icons.delete_outline),
                label: Text(tr(context, '규칙 삭제')),
                onPressed: () async {
                  final ok = await confirmDialog(context,
                      title: tr(context, '규칙 삭제'),
                      message: tr(context, '이 작업은 되돌릴 수 없습니다.'),
                      confirm: tr(context, '삭제'),
                      destructive: true);
                  if (!ok || !context.mounted) return;
                  await ref.read(repositoryProvider).deleteRecurringRule(widget.rule!.id);
                  if (context.mounted) Navigator.of(context).pop();
                },
              ),
              SectionFooter(tr(context, '이미 기록된 거래는 지워지지 않습니다.')),
            ],
          ]);
        }),
      ),
    );
  }

  Widget _dateTile(String label, LocalDay value, ValueChanged<LocalDay> onChanged) => ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        trailing: Text(_mediumDate(context, value)),
        onTap: () async {
          final picked = await showDatePicker(
            context: context,
            initialDate: value.startDate,
            firstDate: DateTime(2000),
            lastDate: DateTime(2100),
          );
          if (picked != null) onChanged(LocalDay.fromDateTime(picked));
        },
      );

  Future<void> _save() async {
    final amount = _amountValue, accountId = _accountId;
    if (amount == null || accountId == null) return;
    setState(() => _saving = true);
    final repo = ref.read(repositoryProvider);
    final rule = widget.rule, template = widget.template;
    final today = LocalDay.today();
    final passed = _startMonthDayPassed;
    try {
      // 이번 달 것도 지금 기록: 시작일보다 앞선 이번 달 기록일도 포함하도록 시작을 그달 1일로 당긴다.
      final start = (rule == null && template == null && passed && _recordThisMonth) ? _start.yearMonth.firstDay : _start;
      final id = await repo.saveRecurringRule(
        id: rule?.id,
        content: _content.text.trim(),
        kind: _kind,
        amount: amount,
        dayOfMonth: _dayOfMonth,
        start: start,
        end: _hasEnd ? _end : null,
        accountId: accountId,
        categoryId: _categoryId,
        memo: _memo,
        isActive: _isActive,
      );
      if (rule == null) {
        if (template != null) {
          // 방금 입력한 거래가 그달 회차다. 기록일을 거래일보다 뒤로 골라도(5일 거래 → 매월 25일) 그달 것은 다시 만들지 않고
          // 다음 달부터 만든다.
          final (:occurrence, :last) = templateOccurrence(dayOfMonth: _dayOfMonth, start: start, templateDay: template.day);
          await repo.setRecurringLastGenerated(id, last.dayNumber);
          await repo.setTransactionRecurringKey(template.id, '$id:${occurrence.dayNumber}');
        } else if (passed && !_recordThisMonth) {
          await repo.setRecurringLastGenerated(id, today.dayNumber);
        }
      } else if (rule.dayOfMonth != _dayOfMonth || rule.startDayNumber != _start.dayNumber) {
        // 날짜를 바꿔도 지난 달을 다시 만들지 않는다.
        final last = rule.lastGeneratedDayNumber > today.dayNumber ? rule.lastGeneratedDayNumber : today.dayNumber;
        await repo.setRecurringLastGenerated(id, last);
      }
      await generateDueRecurring(repo);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showMessage(context, '${tr(context, '저장하지 못했습니다')}: $e');
      }
    }
  }
}

/// 날짜 표시(기기 언어).
String _mediumDate(BuildContext context, LocalDay day) => MaterialLocalizations.of(context).formatMediumDate(day.startDate);
