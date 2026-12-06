import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/currency_code.dart';
import '../../core/decimal_text.dart';
import '../../core/local_day.dart';
import '../../core/messages/card_message_parser.dart';
import '../../core/money.dart';
import '../../core/receipt/receipt_parser.dart';
import '../../core/records.dart';
import '../../data/ledger_snapshot.dart';
import '../../data/message_matching.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repository.dart';
import '../../l10n/tr.dart';
import '../../services/photo_tools.dart';
import '../../services/receipt_scanner.dart';
import '../../ui/components.dart';
import '../settings/recurring_page.dart';
import 'attachments.dart';

/// 새 거래를 미리 채울 값(빠른 입력줄, 카드 문자, 달력에서 고른 날짜).
class TransactionPrefill {
  TransactionPrefill({
    this.kind = TransactionKind.expense,
    this.day,
    this.amount,
    this.currency,
    this.content = '',
    this.memo = '',
    this.accountId,
    this.sourceMessage = '',
  });

  /// 카드·은행 문자에서. 원래 승인을 못 찾은 승인 취소는 수입으로 넣는다.
  factory TransactionPrefill.fromMessage(BuildContext context, MessageDraft message, List<Account> accounts) {
    final merchant = message.merchant ?? '';
    return TransactionPrefill(
      kind: MessageMatching.kindOf(message),
      day: message.day,
      amount: message.amount,
      currency: message.currency,
      content: message.kind == MessageDraftKind.cancel ? tr(context, '취소 · %@', [merchant]) : merchant,
      sourceMessage: message.original,
      accountId: MessageAccountMatcher.match(message, MessageMatching.candidates(accounts)),
    );
  }

  TransactionKind kind;
  LocalDay? day;
  Decimal? amount;
  CurrencyCode? currency;
  String content;
  String memo;
  String? accountId;

  /// 카드·은행 문자 원문.
  String sourceMessage;
}

/// "12월 5일 (금) · 김밥천국 ₩8,500".
String describeTxn(BuildContext context, LedgerSnapshot snap, Txn item) {
  final fallback = snap.categoryById[item.categoryId]?.name ?? tr(context, '미분류');
  return '${dayTitle(context, item.day)} · ${MessageMatching.describe(item, fallbackName: fallback, account: snap.accountById[item.accountId], locale: localeOf(context))}';
}

/// 예산 경고 문장(여러 줄).
String budgetWarningText(BuildContext context, List<BudgetWarning> warnings) => warnings.map((w) {
      final scope = w.scopeCategory ?? tr(context, '전체 예산');
      return tr(context, '%@: 예산 %@ 중 %@ 사용 (%@ 초과)', [
        scope,
        formatMoney(context, Money(w.check.budget, w.currency)),
        formatMoney(context, Money(w.check.spent, w.currency)),
        formatMoney(context, Money(-w.check.remaining, w.currency)),
      ]);
    }).join('\n');

/// 거래 추가·수정. Swift TransactionEditorView 대응.
class TransactionEditorPage extends ConsumerStatefulWidget {
  const TransactionEditorPage({super.key, this.item, this.prefill, this.scan});

  final Txn? item;
  final TransactionPrefill? prefill;

  /// 영수증에서 읽은 값으로 새 거래를 채울 때.
  final ReceiptScan? scan;

  @override
  ConsumerState<TransactionEditorPage> createState() => _TransactionEditorPageState();
}

class _TransactionEditorPageState extends ConsumerState<TransactionEditorPage> {
  TransactionKind kind = TransactionKind.expense;
  LocalDay day = LocalDay.today();
  final amountController = TextEditingController();
  final incomingController = TextEditingController();
  final contentController = TextEditingController();
  final memoController = TextEditingController();
  final tagsController = TextEditingController();
  String? accountId;
  String? counterAccountId;
  String? categoryId;
  bool repeatMonthly = false;
  List<EditorPhoto> photos = [];
  String sourceMessage = '';
  bool loaded = false;
  bool saving = false;

  @override
  void dispose() {
    for (final c in [amountController, incomingController, contentController, memoController, tagsController]) {
      c.dispose();
    }
    super.dispose();
  }

  void _load(LedgerSnapshot snap) {
    if (loaded) return;
    loaded = true;
    final visible = snap.accounts.where((a) => !a.isHidden).toList();
    final item = widget.item;
    if (item == null) {
      accountId = visible.firstOrNull?.id;
      final prefill = widget.prefill;
      if (prefill != null) {
        kind = prefill.kind;
        if (prefill.day != null) day = prefill.day!;
        if (prefill.amount != null) amountController.text = DecimalText.encode(prefill.amount!);
        if (prefill.accountId != null && snap.accountById.containsKey(prefill.accountId)) {
          accountId = prefill.accountId;
        } else if (prefill.currency != null) {
          accountId = visible.where((a) => a.currency == prefill.currency).firstOrNull?.id ?? accountId;
        }
        contentController.text = prefill.content;
        memoController.text = prefill.memo;
        sourceMessage = prefill.sourceMessage;
      }
      final scan = widget.scan;
      if (scan != null) {
        photos = [EditorPhoto(prepared: scan.photo, isReceipt: true)];
        final draft = scan.draft;
        kind = TransactionKind.expense;
        if (draft.day != null) day = draft.day!;
        if (draft.amount != null) amountController.text = DecimalText.encode(draft.amount!);
        if (draft.currency != null) {
          accountId = visible.where((a) => a.currency == draft.currency).firstOrNull?.id ?? accountId;
        }
        contentController.text = draft.merchant ?? '';
      }
      return;
    }
    kind = item.kind;
    day = item.day;
    amountController.text = DecimalText.encode(item.amount);
    accountId = item.accountId;
    counterAccountId = item.counterAccountId;
    incomingController.text = item.incomingAmount == null ? '' : DecimalText.encode(item.incomingAmount!);
    categoryId = item.categoryId;
    contentController.text = item.content;
    memoController.text = item.memo;
    tagsController.text = item.tags.join(', ');
    sourceMessage = item.sourceMessage;
    ref.read(repositoryProvider).watchAttachments(item.id).first.then((list) {
      if (mounted) setState(() => photos = [for (final a in list) EditorPhoto(existing: a, isReceipt: a.isReceipt)]);
    });
  }

  Decimal? get amount => DecimalText.parseAmount(amountController.text)?.abs();
  Decimal? get incomingAmount => DecimalText.parseAmount(incomingController.text)?.abs();

  bool needsIncomingAmount(LedgerSnapshot snap) {
    final a = snap.accountById[accountId], c = snap.accountById[counterAccountId];
    return a != null && c != null && a.currency != c.currency;
  }

  String? validationMessage(BuildContext context, LedgerSnapshot snap) {
    final amount = this.amount;
    if (amount == null || amount <= Decimal.zero) return tr(context, '금액을 입력하세요.');
    if (snap.accountById[accountId] == null) return tr(context, '계좌를 선택하세요.');
    if (kind == TransactionKind.transfer) {
      final counter = snap.accountById[counterAccountId];
      if (counter == null) return tr(context, '입금 계좌를 선택하세요.');
      if (counterAccountId == accountId) return tr(context, '같은 계좌로는 이체할 수 없습니다.');
      if (needsIncomingAmount(snap) && (incomingAmount ?? Decimal.zero) <= Decimal.zero) {
        return tr(context, '통화가 다른 계좌로 이체할 때는 입금액(%@)을 입력하세요.', [counter.currency.code]);
      }
    }
    return null;
  }

  /// 대분류 다음에 소분류를 붙여 보여 준다.
  List<Category> categoryOptions(LedgerSnapshot snap) => [
        for (final top in snap.categories.where((c) => c.parentId == null && c.kind == kind)) ...[
          top,
          ...snap.categories.where((c) => c.parentId == top.id),
        ],
      ];

  /// 지출이 예산을 넘으면 먼저 묻는다(저장은 막지 않는다). 예산이 없으면 바로 저장.
  Future<void> _trySave(LedgerSnapshot snap) async {
    final amount = this.amount, account = snap.accountById[accountId];
    if (amount == null || account == null || saving) return;
    if (kind == TransactionKind.expense) {
      final warnings = await budgetOverruns(ref.read(repositoryProvider), snap,
          amount: amount, currency: account.currency, day: day, categoryId: categoryId, excludingId: widget.item?.id);
      if (!mounted) return;
      if (warnings.isNotEmpty) {
        final go = await confirmDialog(context,
            title: tr(context, '예산을 넘습니다'),
            message: '${budgetWarningText(context, warnings)}\n${tr(context, '그래도 저장할까요?')}',
            confirm: tr(context, '그래도 저장'));
        if (!go) return;
      }
    }
    await _save(snap);
  }

  Future<void> _save(LedgerSnapshot snap) async {
    final amount = this.amount!, repo = ref.read(repositoryProvider);
    setState(() => saving = true);
    try {
      final isTransfer = kind == TransactionKind.transfer;
      final draft = TxnDraft(
        day: day,
        kind: kind,
        amount: amount,
        accountId: accountId!,
        counterAccountId: isTransfer ? counterAccountId : null,
        incomingAmount: isTransfer && needsIncomingAmount(snap) ? incomingAmount : null,
        categoryId: isTransfer ? null : categoryId,
        content: contentController.text.trim(),
        memo: memoController.text,
        tags: tagsController.text.split(',').map((t) => t.trim()).where((t) => t.isNotEmpty).toList(),
        sourceMessage: sourceMessage,
        recurringKey: widget.item?.recurringKey,
        importBatchId: widget.item?.importBatchId,
      );
      final id = await repo.saveTransaction(draft, id: widget.item?.id);
      await _savePhotos(repo, id);
      if (!mounted) return;
      if (widget.item == null && repeatMonthly && !isTransfer) {
        final saved = await repo.transaction(id);
        if (!mounted) return;
        await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => RecurringRuleEditorPage(template: saved)));
      }
      if (mounted) Navigator.pop(context, true);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _savePhotos(LedgerRepository repo, String transactionId) async {
    final existing = await repo.watchAttachments(transactionId).first;
    final keep = {for (final p in photos) ?p.existing?.id};
    for (final old in existing.where((a) => !keep.contains(a.id))) {
      await repo.deleteAttachment(old.id);
      await PhotoTools.deleteFiles(old.imagePath, old.thumbPath);
    }
    var index = 0;
    for (final photo in photos) {
      if (photo.existing != null) {
        await repo.db.execute('UPDATE attachments SET sort_order = ? WHERE id = ?', [index, photo.existing!.id]);
      }
      index++;
    }
    for (final photo in photos.where((p) => p.prepared != null)) {
      final paths = await PhotoTools.save(photo.prepared!);
      await repo.addAttachment(
          transactionId: transactionId, imagePath: paths.imagePath, thumbPath: paths.thumbPath, isReceipt: photo.isReceipt);
    }
  }

  Future<void> _delete() async {
    final item = widget.item;
    if (item == null) return;
    final go = await confirmDialog(context, title: tr(context, '거래 삭제'), confirm: tr(context, '삭제'), destructive: true);
    if (!go || !mounted) return;
    final repo = ref.read(repositoryProvider);
    final attachments = await repo.watchAttachments(item.id).first;
    await repo.deleteTransactions([item.id]);
    for (final a in attachments) {
      await PhotoTools.deleteFiles(a.imagePath, a.thumbPath);
    }
    if (mounted) Navigator.pop(context, true);
  }

  Widget _accountField(LedgerSnapshot snap, String label, String? value, ValueChanged<String?> onChanged) {
    final visible = snap.accounts.where((a) => !a.isHidden || a.id == value).toList();
    return DropdownButtonFormField<String?>(
      key: ValueKey('$label$value'),
      initialValue: visible.any((a) => a.id == value) ? value : null,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        DropdownMenuItem(value: null, child: Text(tr(context, '선택'))),
        for (final a in visible) DropdownMenuItem(value: a.id, child: Text('${a.name} (${a.currency.code})')),
      ],
      onChanged: (v) => setState(() => onChanged(v)),
    );
  }

  @override
  Widget build(BuildContext context) => SnapshotBuilder(builder: (context, snap) {
        _load(snap);
        final message = validationMessage(context, snap);
        final account = snap.accountById[accountId];
        final counter = snap.accountById[counterAccountId];
        final options = categoryOptions(snap);
        return Scaffold(
          appBar: AppBar(
            title: Text(tr(context, widget.item == null ? '거래 추가' : '거래 수정')),
            actions: [
              if (widget.item != null)
                IconButton(tooltip: tr(context, '삭제'), icon: const Icon(Icons.delete_outline), onPressed: _delete),
              TextButton(
                onPressed: message != null || saving ? null : () => _trySave(snap),
                child: Text(tr(context, '저장')),
              ),
            ],
          ),
          body: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
            if (widget.scan != null) ReceiptSection(scan: widget.scan!, accountWarning: _receiptAccountWarning(context, snap)),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: SegmentedButton<TransactionKind>(
                segments: [
                  for (final k in TransactionKind.values) ButtonSegment(value: k, label: Text(tr(context, k.title))),
                ],
                selected: {kind},
                onSelectionChanged: (s) => setState(() {
                  kind = s.first;
                  if (snap.categoryById[categoryId]?.kind != kind) categoryId = null;
                }),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event),
                  title: Text(tr(context, '날짜')),
                  trailing: Text(dayTitle(context, day)),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: day.startDate,
                      firstDate: DateTime(1970),
                      lastDate: DateTime(2100),
                    );
                    if (picked != null) setState(() => day = LocalDay.fromDateTime(picked));
                  },
                ),
                TextField(
                  controller: amountController,
                  autofocus: widget.item == null && amountController.text.isEmpty,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: tr(context, '금액'), suffixText: account?.currency.code),
                  onChanged: (_) => setState(() {}),
                ),
                _accountField(snap, tr(context, kind == TransactionKind.transfer ? '출금 계좌' : '계좌'), accountId, (v) => accountId = v),
                if (kind == TransactionKind.transfer) ...[
                  _accountField(snap, tr(context, '입금 계좌'), counterAccountId, (v) => counterAccountId = v),
                  if (needsIncomingAmount(snap) && counter != null)
                    TextField(
                      controller: incomingController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(labelText: tr(context, '입금액'), suffixText: counter.currency.code),
                      onChanged: (_) => setState(() {}),
                    ),
                ] else
                  DropdownButtonFormField<String?>(
                    key: ValueKey('category$kind$categoryId'),
                    initialValue: options.any((c) => c.id == categoryId) ? categoryId : null,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: tr(context, '분류')),
                    items: [
                      DropdownMenuItem(value: null, child: Text(tr(context, '미분류'))),
                      for (final c in options)
                        DropdownMenuItem(value: c.id, child: Text(c.parentId == null ? c.name : '   · ${c.name}')),
                    ],
                    onChanged: (v) => setState(() => categoryId = v),
                  ),
              ]),
            ),
            if (widget.item == null && kind != TransactionKind.transfer) ...[
              SwitchListTile(
                title: Text(tr(context, '매월 반복 (고정 지출·수입으로 등록)')),
                value: repeatMonthly,
                onChanged: (v) => setState(() => repeatMonthly = v),
              ),
              if (repeatMonthly) SectionFooter(tr(context, '저장하면 매월 같은 날 자동으로 기록할 규칙을 확인합니다.')),
            ],
            PhotoAttachmentsSection(photos: photos, onChanged: (list) => setState(() => photos = list)),
            if (sourceMessage.isNotEmpty) ...[
              SectionHeader(tr(context, '받은 문자')),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SelectableText(sourceMessage, style: Theme.of(context).textTheme.bodyMedium),
              ),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Column(children: [
                TextField(controller: contentController, decoration: InputDecoration(labelText: tr(context, '내용(가맹점)'))),
                TextField(
                  controller: memoController,
                  minLines: 1,
                  maxLines: 5,
                  decoration: InputDecoration(labelText: tr(context, '메모')),
                ),
                TextField(controller: tagsController, decoration: InputDecoration(labelText: tr(context, '태그(쉼표로 구분)'))),
              ]),
            ),
            if (message != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Text(message, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.red)),
              ),
          ]),
        );
      });

  /// 영수증 통화와 같은 통화의 계좌가 없을 때.
  String? _receiptAccountWarning(BuildContext context, LedgerSnapshot snap) {
    final currency = widget.scan?.draft.currency;
    if (currency == null) return null;
    if (snap.accounts.any((a) => !a.isHidden && a.currency == currency)) return null;
    return tr(context, '영수증 통화(%@) 계좌가 없습니다. 계좌를 확인하세요.', [currency.code]);
  }
}

/// 입력 화면 위쪽에 붙는 '영수증에서 읽은 내용' 구역.
class ReceiptSection extends StatelessWidget {
  const ReceiptSection({super.key, required this.scan, required this.accountWarning});

  final ReceiptScan scan;
  final String? accountWarning;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    Widget warn(String text) => Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.warning_amber, size: 16, color: Colors.orange),
            const SizedBox(width: 4),
            Expanded(child: Text(text, style: small?.copyWith(color: Colors.orange))),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionHeader(tr(context, '영수증')),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Image.memory(scan.photo.thumbnail, width: 72, height: 96, fit: BoxFit.cover),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (!scan.ocrAvailable)
                Text(tr(context, '이 기기에서는 영수증 글자 인식을 아직 지원하지 않습니다. 사진만 첨부했으니 값을 직접 입력하세요.'), style: small)
              else ...[
                Text(tr(context, '영수증에서 읽은 값을 채웠습니다. 저장 전에 확인하세요.'), style: small),
                if (scan.draft.amount == null)
                  warn(tr(context, '금액을 찾지 못했습니다'))
                else if (scan.draft.amountSource == ReceiptAmountSource.largestAmount)
                  warn(tr(context, '합계 항목을 못 찾아 가장 큰 금액을 넣었습니다')),
                if (scan.draft.day == null) warn(tr(context, '날짜를 찾지 못해 오늘로 넣었습니다')),
              ],
              if (accountWarning != null) warn(accountWarning!),
            ]),
          ),
        ]),
      ),
      if (scan.ocrAvailable)
        ExpansionTile(
          title: Text(tr(context, '인식된 글자 (%lld줄)', [scan.lines.length]), style: small),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: SelectableText(scan.lines.join('\n'), style: small?.copyWith(fontFamily: 'monospace')),
            ),
          ],
        ),
    ]);
  }
}
