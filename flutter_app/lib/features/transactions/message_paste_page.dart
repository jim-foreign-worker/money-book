import 'package:decimal/decimal.dart';
import 'package:flutter/services.dart' show Clipboard;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/currency_code.dart';
import '../../core/local_day.dart';
import '../../core/messages/card_message_parser.dart';
import '../../core/money.dart';
import '../../core/records.dart';
import '../../data/ledger_snapshot.dart';
import '../../data/message_matching.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repository.dart';
import '../../l10n/tr.dart';
import '../../ui/components.dart';
import 'transaction_editor.dart';
import '../../services/analytics.dart';

class _Row {
  _Row({required this.draft, required this.accountId, required this.include});

  final MessageDraft draft;
  String? accountId;
  bool include;
  bool isDuplicate = false;

  /// 승인 취소: 지울 원래 승인 거래(이미 저장된 것).
  Txn? cancels;

  /// 승인 취소: 같이 붙여 넣은 승인과 서로 상쇄돼 둘 다 뺐다.
  bool offsetInBatch = false;

  /// 사용자가 체크나 계좌를 직접 바꿨다(다시 읽어도 유지).
  bool touched = false;

  /// 저장하면 무엇을 하는지 정해졌는지(계좌를 골랐거나, 지울 원래 거래가 있음).
  bool get isReady => accountId != null || cancels != null;
}

/// 카드·은행 문자 여러 건을 한꺼번에 붙여 넣고, 확인한 뒤 저장한다.
class MessagePastePage extends ConsumerStatefulWidget {
  const MessagePastePage({super.key, this.initialText = ''});

  final String initialText;

  @override
  ConsumerState<MessagePastePage> createState() => _MessagePastePageState();
}

class _MessagePastePageState extends ConsumerState<MessagePastePage> {
  late final textController = TextEditingController(text: widget.initialText);
  List<_Row> rows = [];
  MessageMatching? matching;
  bool saving = false;

  /// 저장된 거래·계좌를 불러온 뒤 한 번이라도 읽었는지. 그 뒤로는 글이 바뀔 때만 다시 읽는다.
  bool parsedOnce = false;

  @override
  void initState() {
    super.initState();
    MessageMatching.load().then((m) {
      if (mounted) setState(() => matching = m);
    });
  }

  @override
  void dispose() {
    textController.dispose();
    super.dispose();
  }

  int get saveCount => rows.where((r) => r.include && r.isReady).length;

  List<_Row> _reparse(LedgerSnapshot snap, List<Txn> existing, MessageMatching matching) {
    final today = LocalDay.today();
    final candidates = MessageMatching.candidates(snap.accounts);
    final result = <_Row>[];
    final claimed = <String>{};
    for (final draft in CardMessageParser.parseMany(textController.text, today: today)) {
      final accountId = MessageAccountMatcher.match(draft, candidates);
      final day = draft.day ?? today;
      final row = _Row(draft: draft, accountId: accountId, include: true);
      // 이미 저장된 거래, 또는 이번에 앞서 붙여 넣은 문자와 같으면 중복.
      final sameInBatch = result.any((other) {
        final otherDay = other.draft.day ?? today;
        if (MessageMatching.normalize(other.draft.original) == MessageMatching.normalize(draft.original)) return true;
        return other.accountId != null &&
            other.accountId == accountId &&
            otherDay == day &&
            other.draft.amount == draft.amount &&
            MessageMatching.kindOf(other.draft) == MessageMatching.kindOf(draft) &&
            other.draft.kind == draft.kind;
      });
      if (sameInBatch || matching.isDuplicate(draft, day, accountId, existing)) {
        row.isDuplicate = true;
        row.include = false;
      } else if (draft.kind == MessageDraftKind.cancel) {
        // 같이 붙여 넣은 승인을 먼저(바로 앞 승인일수록 원래 거래일 가능성이 높다), 없으면 저장된 거래에서.
        final index = result.lastIndexWhere(
            (other) => other.include && MessageMatching.isApproval(other.draft, other.accountId, draft, accountId, today));
        if (index >= 0) {
          result[index]
            ..include = false
            ..offsetInBatch = true;
          row
            ..include = false
            ..offsetInBatch = true;
        } else {
          final approval =
              MessageMatching.approval(draft, day, accountId, existing, accounts: snap.accountById, excluding: claimed);
          if (approval != null) {
            row.cancels = approval;
            claimed.add(approval.id);
          }
        }
      }
      result.add(row);
    }
    return result;
  }

  void _refresh() {
    final snap = ref.read(snapshotProvider).value;
    final existing = ref.read(allTransactionsProvider).value;
    if (snap == null || existing == null || matching == null) return;
    parsedOnce = true;
    // 사용자가 직접 고른 계좌·체크는 같은 문자면 그대로 둔다.
    final kept = {
      for (final r in rows.where((r) => r.touched)) MessageMatching.normalize(r.draft.original): r,
    };
    final next = _reparse(snap, existing, matching!);
    for (final row in next) {
      final old = kept[MessageMatching.normalize(row.draft.original)];
      if (old == null) continue;
      row
        ..accountId = old.accountId
        ..include = old.include
        ..touched = true;
    }
    setState(() => rows = next);
  }

  Future<void> _save(LedgerSnapshot snap) async {
    final repo = ref.read(repositoryProvider);
    final today = LocalDay.today();
    final months = <YearMonth>{};
    var saved = 0;
    setState(() => saving = true);
    try {
      final toDelete = <String>[];
      // 화면 문구로 내용을 만드는 부분은 저장(비동기) 전에 미리 한다.
      final prefills = {
        for (final row in rows.where((r) => r.include && r.cancels == null))
          row: TransactionPrefill.fromMessage(context, row.draft, snap.accounts),
      };
      await repo.db.writeTransaction((tx) async {
        for (final row in rows.where((r) => r.include)) {
          if (row.cancels != null) {
            toDelete.add(row.cancels!.id);
            saved++;
            continue;
          }
          final account = snap.accountById[row.accountId];
          if (account == null) continue;
          final prefill = prefills[row]!;
          final day = row.draft.day ?? today;
          await repo.saveTransaction(
            TxnDraft(day: day, kind: prefill.kind, amount: row.draft.amount, accountId: account.id, content: prefill.content,
                sourceMessage: prefill.sourceMessage),
            tx: tx,
          );
          if (prefill.kind == TransactionKind.expense) months.add(day.yearMonth);
          saved++;
        }
      });
      if (toDelete.isNotEmpty) await repo.deleteTransactions(toDelete);
      for (var i = 0; i < saved - toDelete.length; i++) {
        Analytics.instance.track('transaction_added', {'source': 'message'});
      }
      for (final row in rows.where((r) => r.include && r.cancels != null)) {
        await matching!.rememberCancellation(row.draft.original);
      }
    } catch (e) {
      if (mounted) {
        setState(() => saving = false);
        await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(tr(c, '저장하지 못했습니다')),
            content: Text('$e'),
            actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(tr(c, '확인')))],
          ),
        );
      }
      return;
    }
    // 저장은 막지 않고, 예산을 넘었으면 알려 준다(예산이 없으면 조용히).
    final warnings = <BudgetWarning>[];
    for (final month in months.toList()..sort((a, b) => a.key.compareTo(b.key))) {
      warnings.addAll(await budgetOverruns(repo, snap, amount: Decimal.zero, currency: CurrencyCode.krw, day: month.firstDay));
    }
    if (!mounted) return;
    if (warnings.isNotEmpty) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(tr(c, '저장했습니다')),
          content: Text('${tr(c, '%lld건을 저장했습니다.', [saved])}\n${budgetWarningText(c, warnings)}'),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(tr(c, '확인')))],
        ),
      );
    }
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    // 처음 불러올 때만 저장된 거래·계좌에 맞춰 읽는다. 그 뒤 DB가 바뀌어도(저장 중 포함) 고른 내용을 지우지 않는다.
    ref.listen(allTransactionsProvider, (_, _) {
      if (!parsedOnce) _refresh();
    });
    ref.listen(snapshotProvider, (_, _) {
      if (!parsedOnce) _refresh();
    });
    if (!parsedOnce && textController.text.isNotEmpty && matching != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !parsedOnce) _refresh();
      });
    }
    return SnapshotBuilder(builder: (context, snap) {
      final small = Theme.of(context).textTheme.bodySmall;
      final secondary = Theme.of(context).colorScheme.outline;
      return Scaffold(
        appBar: AppBar(
          title: Text(tr(context, '모아서 붙여넣기')),
          actions: [
            TextButton(
              onPressed: saveCount == 0 || saving ? null : () => _save(snap),
              child: Text(tr(context, '%lld건 저장', [saveCount])),
            ),
          ],
        ),
        body: CenteredListView(maxWidth: 720, bottom: 32, children: [
          SectionHeader(tr(context, '문자')),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: textController,
              minLines: 6,
              maxLines: 12,
              decoration: const InputDecoration(border: OutlineInputBorder()),
              onChanged: (_) => _refresh(),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.content_paste),
              label: Text(tr(context, '클립보드에서 붙여넣기')),
              onPressed: () async {
                final data = await Clipboard.getData(Clipboard.kTextPlain);
                if (data?.text != null) {
                  textController.text = data!.text!;
                  _refresh();
                }
              },
            ),
          ),
          SectionFooter(tr(context, '카드 승인·취소, 은행 입출금 문자를 여러 건 붙여 넣으세요. [Web발신]이나 빈 줄로 나눕니다.')),
          SectionHeader(tr(context, '읽은 거래 %lld건', [rows.length])),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(tr(context, '읽은 거래가 없습니다'), style: TextStyle(color: secondary)),
            ),
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 16, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Checkbox(value: row.include, onChanged: (v) => setState(() => row
                            ..include = v ?? false
                            ..touched = true)),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(row.draft.merchant ?? tr(context, '(가맹점 없음)'), maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text(
                        [row.draft.day?.iso ?? tr(context, '날짜 없음 → 오늘'), ?row.draft.issuer].join(' · '),
                        style: small?.copyWith(color: secondary),
                      ),
                    ]),
                  ),
                  AmountText(Money(row.draft.amount, row.draft.currency),
                      kind: row.draft.kind == MessageDraftKind.expense ? TransactionKind.expense : TransactionKind.income),
                ]),
                Padding(
                  padding: const EdgeInsets.only(left: 44),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (row.cancels != null)
                      Text(tr(context, '승인 취소 → 원래 거래(%@)를 지웁니다', [describeTxn(context, snap, row.cancels!)]),
                          style: small?.copyWith(color: Colors.orange))
                    else ...[
                      DropdownButton<String?>(
                        value: row.accountId,
                        isDense: true,
                        hint: Text(tr(context, '선택'), style: small),
                        items: [
                          DropdownMenuItem(value: null, child: Text(tr(context, '선택'), style: small)),
                          for (final a in snap.accounts.where((a) => !a.isHidden && a.currency == row.draft.currency))
                            DropdownMenuItem(value: a.id, child: Text(a.name, style: small)),
                        ],
                        onChanged: (v) => setState(() => row
                          ..accountId = v
                          ..touched = true),
                      ),
                      if (row.offsetInBatch)
                        Text(
                            tr(context,
                                row.draft.kind == MessageDraftKind.cancel ? '같이 붙여 넣은 승인과 상쇄되어 둘 다 뺐습니다' : '같이 붙여 넣은 승인 취소와 상쇄되어 둘 다 뺐습니다'),
                            style: small?.copyWith(color: Colors.orange))
                      else if (row.draft.kind == MessageDraftKind.cancel)
                        Text(tr(context, '원래 승인을 찾지 못해 수입으로 기록합니다'), style: small?.copyWith(color: Colors.orange)),
                      if (row.accountId == null)
                        Text(tr(context, '계좌를 고르세요(%@)', [row.draft.currency.code]), style: small?.copyWith(color: Colors.red)),
                    ],
                    if (row.isDuplicate)
                      Text(tr(context, '이미 기록했거나 같이 붙여 넣은 문자와 같아 뺐습니다'), style: small?.copyWith(color: Colors.orange)),
                  ]),
                ),
              ]),
            ),
        ]),
      );
    });
  }
}
