import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/currency_code.dart';
import '../../core/local_day.dart';
import '../../core/money.dart';
import '../../core/reconcile/bank_statement.dart';
import '../../core/reconcile/ledger_reconciler.dart';
import '../../core/reconcile/merchant_rule.dart';
import '../../core/records.dart';
import '../../data/ledger_snapshot.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repository.dart';
import '../../l10n/tr.dart';
import '../../services/analytics.dart';
import '../../services/spreadsheet_service.dart';
import '../../ui/components.dart';
import '../../ui/search_picker.dart';
import 'merchant_rules_page.dart';
import 'reconcile_report.dart';
import 'spreadsheet_l10n.dart';

/// 은행 명세서 대사: 명세서를 올리면 잔액을 검증하고, 결제·환불을 상계한 뒤 남은 실제 지출을 가계부와 대조한다.
/// Swift ReconcileView 이식. (경비정산 상계 R4~R11은 정산 데이터 입력 경로가 정해지면 붙인다.)
class ReconcilePage extends ConsumerStatefulWidget {
  const ReconcilePage({super.key});

  @override
  ConsumerState<ReconcilePage> createState() => _ReconcilePageState();
}

class _ReconcilePageState extends ConsumerState<ReconcilePage> {
  String? _accountId;
  Checkpoint? _checkpoint;
  ReconcileReport? _report;
  List<MerchantRule> _rules = MerchantRule.defaults;
  final Set<int> _addedIds = {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Analytics.instance.featureUsed('reconcile');
    _reloadRules();
  }

  Future<void> _reloadRules() async {
    final rules = await MerchantRuleStore.load();
    if (mounted) setState(() => _rules = rules);
  }

  Future<void> _selectAccount(String? id) async {
    setState(() {
      _accountId = id;
      _report = null;
      _checkpoint = null;
    });
    if (id == null) return;
    final checkpoint = await Checkpoint.load(id);
    if (mounted && _accountId == id) setState(() => _checkpoint = checkpoint);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, '은행 명세서 대사')),
        bottom: _busy ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2)) : null,
      ),
      body: SnapshotBuilder(builder: (context, snap) {
        final account = snap.accountById[_accountId];
        final report = _report;
        return constrainedBody(ListView(children: [
          ..._setupSection(snap, account),
          if (report != null && account != null) ..._reportSections(report, account),
          const SizedBox(height: 32),
        ]), maxWidth: 900);
      }),
    );
  }

  // ───────── 설정 ─────────

  List<Widget> _setupSection(LedgerSnapshot snap, Account? account) {
    final visible = snap.accounts.where((a) => !a.isHidden).toList();
    final checkpoint = _checkpoint;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: SearchPickerField(
          title: tr(context, '계좌'),
          value: account?.id,
          decoration: InputDecoration(labelText: tr(context, '계좌')),
          options: [
            PickerOption(null, tr(context, '선택')),
            for (final a in visible) PickerOption(a.id, tr(context, '%@ (%@)', [a.name, a.currency.code])),
          ],
          onChanged: _selectAccount,
        ),
      ),
      Builder(
        builder: (_) => ListTile(
          leading: const Icon(Icons.file_copy_outlined),
          title: Text(tr(context, '명세서 파일 선택 (여러 개 가능)')),
          enabled: account != null && !_busy,
          onTap: account == null ? null : () => _run(snap, account),
        ),
      ),
      ListTile(
        leading: const Icon(Icons.list_alt),
        title: Text(tr(context, '가맹점 분류 사전')),
        trailing: const Icon(Icons.chevron_right),
        onTap: () async {
          await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MerchantRulesPage()));
          await _reloadRules();
        },
      ),
      if (account != null && checkpoint != null)
        ListTile(
          dense: true,
          leading: const Icon(Icons.verified_outlined),
          title: Text(
            tr(context, '지난 확인: %@까지 %@', [checkpoint.day.iso, formatMoney(context, Money(checkpoint.balance, account.currency))]),
            style: TextStyle(color: Theme.of(context).colorScheme.outline),
          ),
        ),
      SectionFooter(tr(context, '지금은 Techcombank 명세서(SaoKeTK_*.xlsx)를 읽습니다. 잔액 체인 검증 → 결제·환불 상계 → 가계부 대조 순서로 진행하고, 정리 후 잔액이 은행 기말잔액과 차이 0인지 확인합니다.')),
    ];
  }

  // ───────── 결과 ─────────

  String _fmt(Decimal value, CurrencyCode currency) => formatMoney(context, Money(value, currency));

  List<Object> _localizedArgs(List<Object> args) => [for (final a in args) a is Money ? formatMoney(context, a) : a];

  List<Widget> _reportSections(ReconcileReport report, Account account) {
    final currency = report.currency;
    Widget amount(Decimal v, [TransactionKind? kind]) => AmountText(Money(v, currency), kind: kind);
    final widgets = <Widget>[];

    if (report.warnings.isNotEmpty) {
      widgets.add(SectionHeader(tr(context, '확인 필요')));
      for (final w in report.warnings) {
        final color = w.isBlocking ? Colors.red : Colors.orange;
        widgets.add(ListTile(
          dense: true,
          leading: Icon(w.isBlocking ? Icons.dangerous : Icons.warning_amber_rounded, color: color),
          title: Text(tr(context, w.key, _localizedArgs(w.args)), style: TextStyle(color: color)),
        ));
      }
    }

    final offset = report.offset;
    if (report.isBlocked) {
      widgets.add(Padding(
        padding: const EdgeInsets.all(16),
        child: Text(tr(context, '잔액 체인이 깨진 명세서가 있어 상계와 대조를 멈췄습니다. 빠진 기간의 명세서를 받거나 은행에 문의하세요.'),
            style: const TextStyle(color: Colors.red)),
      ));
      return widgets;
    }
    if (offset == null) return widgets;

    Widget labeled(String label, Widget value) => ListTile(dense: true, title: Text(label), trailing: value);
    widgets.addAll([
      SectionHeader(tr(context, '요약 · %@', [report.fileNames])),
      labeled(tr(context, '기초잔액'), amount(offset.opening)),
      labeled(tr(context, '입금(상계 후)'), amount(offset.totalDeposit, TransactionKind.income)),
      labeled(tr(context, '출금(상계 후)'), amount(offset.totalWithdrawal, TransactionKind.expense)),
      labeled(tr(context, '정리 후 기말잔액'), amount(offset.cleanClosing)),
      labeled(tr(context, '은행 기말잔액'), amount(offset.bankClosing)),
      labeled(
        tr(context, '차이'),
        offset.difference == Decimal.zero
            ? const Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.check_circle, color: Colors.green, size: 18),
                SizedBox(width: 4),
                Text('0', style: TextStyle(color: Colors.green)),
              ])
            : AmountText(Money(offset.difference, currency), style: const TextStyle(color: Colors.red)),
      ),
    ]);
    if (offset.difference == Decimal.zero && offset.lines.isNotEmpty) {
      final last = offset.lines.last;
      widgets.add(ListTile(
        leading: const Icon(Icons.verified_outlined),
        title: Text(tr(context, '%@까지 확인됨으로 기록', [last.row.postedDay.iso])),
        textColor: Theme.of(context).colorScheme.primary,
        iconColor: Theme.of(context).colorScheme.primary,
        onTap: () => _saveCheckpoint(account, last.row.postedDay, last.cleanBalance, report),
      ));
    }

    final ledger = report.ledger;
    if (ledger != null) widgets.addAll(_ledgerSections(ledger, account, currency));

    widgets.add(SectionHeader(tr(context, '상계 내역 (%lld쌍)', [offset.pairs.length])));
    final caption = Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.outline);
    for (final pair in offset.pairs) {
      final net = pair.net;
      widgets.add(Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(pair.rule.rawValue, style: caption?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(width: 8),
            Expanded(child: Text(_merchant(pair.payment), maxLines: 1, overflow: TextOverflow.ellipsis)),
            amount(pair.payment.withdrawal, TransactionKind.expense),
          ]),
          Text(
            tr(context, '%@ ↔ %@ 환불 %@', [pair.payment.day.iso, pair.refund.day.iso, _fmt(pair.refund.deposit, currency)]) +
                (net == null ? '' : ' ${tr(context, '→ 순 %@', [_fmt(net, currency)])}'),
            style: caption,
          ),
          Text(tr(context, pair.reason), style: caption?.copyWith(fontSize: 11)),
        ]),
      ));
    }

    final deposits = offset.remainingDeposits;
    widgets.add(SectionHeader(tr(context, '남은 입금 (%lld건)', [deposits.length])));
    for (final line in deposits) {
      widgets.add(_statementLine(line.row, line.cleanBalance, currency));
    }

    widgets.add(SectionHeader(tr(context, '정리된 거래 · 정리 잔액')));
    for (final line in offset.lines.reversed) {
      widgets.add(_statementLine(line.row, line.cleanBalance, currency));
    }
    return widgets;
  }

  List<Widget> _ledgerSections(LedgerReconciliation ledger, Account account, CurrencyCode currency) {
    final missing = ledger.bankOnly.where((b) => b.kind == BankOnlyKind.missingInLedger).toList();
    final company = ledger.bankOnly.where((b) => b.kind == BankOnlyKind.companyExpenseCandidate).toList();
    final suspicious = ledger.ledgerOnly.where((l) => l.kind == LedgerOnlyKind.suspicious).toList();
    final outOfRange = ledger.ledgerOnly.where((l) => l.kind == LedgerOnlyKind.outOfRange).toList();
    final caption = Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.outline);
    Widget count(String label, int n) => ListTile(dense: true, title: Text(label), trailing: Text('$n'));

    final widgets = <Widget>[
      SectionHeader(tr(context, '가계부 대조')),
      count(tr(context, '1:1 매칭'), ledger.matches.where((m) => m.method == LedgerMatchMethod.oneToOne).length),
      count(tr(context, '영수증 합산 매칭'), ledger.matches.where((m) => m.method == LedgerMatchMethod.subsetSum).length),
      count(tr(context, '가계부 누락'), missing.length),
      count(tr(context, '오기입 의심'), suspicious.length),
      SectionFooter(tr(context, '금액이 같고 날짜가 ±1일이면 1:1로, 영수증 한 장을 품목별로 나눠 적었으면 합이 같은 항목들로 묶습니다. 날짜는 상세내용의 실거래일(NGAY)을 씁니다.')),
    ];

    if (missing.isNotEmpty) {
      widgets.add(SectionHeader(tr(context, '가계부 누락 — 개인 지출인데 안 적음')));
      for (final item in missing) {
        final added = _addedIds.contains(item.row.id);
        widgets.add(_statementLine(
          item.row,
          null,
          currency,
          trailing: TextButton(
            onPressed: added ? null : () => _addToLedger(item, account),
            child: Text(tr(context, added ? '추가됨' : '추가')),
          ),
        ));
      }
    }
    if (suspicious.isNotEmpty) {
      widgets.add(SectionHeader(tr(context, '오기입 의심 — 가계부에만 있음')));
      for (final item in suspicious) {
        widgets.add(Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('${item.entry.day.iso} ${item.entry.content}')),
              AmountText(Money(item.entry.amount, currency), kind: TransactionKind.expense),
            ]),
            for (final row in item.similarBank)
              Text(tr(context, '은행: %@ %@ %@', [row.day.iso, _merchant(row), _fmt(row.withdrawal, currency)]), style: caption),
          ]),
        ));
      }
    }
    if (company.isNotEmpty) {
      widgets.add(SectionHeader(tr(context, '회사 경비 후보 — 아직 청구 안 한 건')));
      for (final item in company) {
        widgets.add(_statementLine(item.row, null, currency));
      }
      widgets.add(SectionFooter(tr(context, '가맹점이 교통·식대 사전에 있습니다. 회사에 청구할 건이면 가계부에 적지 않는 게 맞습니다.')));
    }
    if (outOfRange.isNotEmpty) {
      widgets.add(SectionHeader(tr(context, '명세서 기간 밖 (정상, %lld건)', [outOfRange.length])));
      for (final item in outOfRange) {
        widgets.add(ListTile(
          dense: true,
          title: Text('${item.entry.day.iso} ${item.entry.content}', style: TextStyle(color: Theme.of(context).colorScheme.outline)),
          trailing: AmountText(Money(item.entry.amount, currency), kind: TransactionKind.expense),
        ));
      }
    }
    return widgets;
  }

  Widget _statementLine(StatementRow row, Decimal? balance, CurrencyCode currency, {Widget? trailing}) {
    final caption = Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.outline);
    final isWithdrawal = row.withdrawal > Decimal.zero;
    final dayText = row.day.iso +
        (row.tradeDay != null && row.tradeDay != row.postedDay ? ' ${tr(context, '(기표 %@)', [row.postedDay.iso])}' : '');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_merchant(row), maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(dayText, style: caption),
          ]),
        ),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          AmountText(Money(isWithdrawal ? row.withdrawal : row.deposit, currency),
              kind: isWithdrawal ? TransactionKind.expense : TransactionKind.income),
          if (balance != null) Text(_fmt(balance, currency), style: caption),
        ]),
        ?trailing,
      ]),
    );
  }

  String _merchant(StatementRow row) {
    final label = MerchantRule.match(row, _rules)?.category;
    final text = row.counterparty.isEmpty ? row.detail : row.counterparty;
    return label == null ? text : '$label · $text';
  }

  // ───────── 실행 ─────────

  Future<void> _run(LedgerSnapshot snap, Account account) async {
    try {
      final files = await SpreadsheetService.pickSpreadsheets();
      if (files.isEmpty || !mounted) return;
      setState(() {
        _busy = true;
        _addedIds.clear();
      });
      final statements = <BankStatement>[];
      for (final file in files) {
        final table = SpreadsheetService.readTable(file.bytes, file.name);
        if (!TechcombankStatementParser.looksLike(table)) throw UnsupportedStatementError(file.name);
        statements.add(TechcombankStatementParser.parse(table: table, fileName: file.name));
      }
      final repo = ref.read(repositoryProvider);
      final entries = await _ledgerExpenses(repo, snap, account.id);
      final known = await Checkpoint.knownReferences(account.id);
      final report = ReconcileReport.make(
          statements: statements, currency: account.currency, expenses: entries, rules: _rules, knownReferences: known);
      if (mounted && _accountId == account.id) setState(() => _report = report);
    } catch (e) {
      if (mounted) await showErrorDialog(context, tr(context, '명세서를 읽지 못했습니다'), _errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _errorText(Object e) => switch (e) {
        UnsupportedStatementError() => tr(context, UnsupportedStatementError.messageKey, [e.fileName]),
        StatementParseError() => tr(context, e.errorDescription),
        SpreadsheetError() => tr(context, e.messageKey),
        _ => '$e',
      };

  /// 대사 계좌(출금 계좌)와 거기서 바로 빠지는 체크카드의 지출. 내용이 비었으면 분류 이름.
  static Future<List<LedgerEntry>> _ledgerExpenses(LedgerRepository repo, LedgerSnapshot snap, String accountId) async {
    final ids = [accountId, for (final a in snap.accounts) if (snap.debitAccountOf(a)?.id == accountId) a.id];
    final rows = await repo.db.getAll(
        "SELECT * FROM transactions WHERE household_id = ? AND account_id IN (${ids.map((_) => '?').join(', ')}) AND kind = 'expense'",
        [repo.householdId, ...ids]);
    return rows
        .map(Txn.new)
        .map((t) => LedgerEntry(
              id: t.id,
              day: t.day,
              amount: t.amount,
              content: t.content.isEmpty ? (snap.categoryById[t.categoryId]?.name ?? '') : t.content,
            ))
        .toList();
  }

  Future<void> _addToLedger(BankOnly item, Account account) async {
    final row = item.row;
    final content = item.merchant?.category ??
        (row.counterparty.isEmpty ? (row.detail.length > 40 ? row.detail.substring(0, 40) : row.detail) : row.counterparty);
    try {
      await ref.read(repositoryProvider).saveTransaction(TxnDraft(
            day: row.day,
            kind: TransactionKind.expense,
            amount: row.withdrawal,
            accountId: account.id,
            content: content,
            memo: row.detail,
          ));
      if (mounted) setState(() => _addedIds.add(row.id));
    } catch (e) {
      if (mounted) await showErrorDialog(context, tr(context, '저장하지 못했습니다'), '$e');
    }
  }

  Future<void> _saveCheckpoint(Account account, LocalDay day, Decimal balance, ReconcileReport report) async {
    final checkpoint = Checkpoint(day: day, balance: balance);
    await Checkpoint.save(account.id, checkpoint, references: report.references);
    if (mounted && _accountId == account.id) setState(() => _checkpoint = checkpoint);
  }
}
