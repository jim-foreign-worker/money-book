import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' hide YearPicker;
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/home_shell.dart' show isDesktop;
import '../../core/local_day.dart';
import '../../core/messages/card_message_parser.dart';
import '../../core/money.dart';
import '../../data/ledger_snapshot.dart';
import '../../data/message_matching.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../l10n/tr.dart';
import '../../services/receipt_scanner.dart';
import '../../ui/components.dart';
import '../../ui/top_notice.dart';
import '../settings/pending_cancellations_page.dart';
import 'billing_pending_page.dart';
import 'refund_pending_page.dart';
import 'analytics_consent_card.dart';
import 'attachments.dart';
import 'heard_from_card.dart';
import 'ledger_tabs.dart';
import 'message_paste_page.dart';
import 'transaction_editor.dart';
import 'transaction_filter.dart';

/// 거래 탭. Swift TransactionsView 대응: 일일·달력·월별·요약, 검색·필터, 빠른 입력줄, 문자 붙여넣기, 영수증.
class TransactionsPage extends ConsumerStatefulWidget {
  const TransactionsPage({super.key, this.tabs = LedgerTab.values});

  /// 위쪽 탭으로 보여 줄 보기. Mac·Windows 는 거래 화면에 일일·월별만 두고 달력은 왼쪽 메뉴의 따로 된 화면으로,
  /// 요약은 그 달력 화면 아래로 옮긴다. 하나뿐이면 탭 줄을 감춘다.
  final List<LedgerTab> tabs;

  /// 탭이 하나뿐인 화면(데스크톱 달력)은 마지막 탭을 기억하지 않는다.
  bool get _single => tabs.length == 1;

  @override
  ConsumerState<TransactionsPage> createState() => _TransactionsPageState();
}

class _TransactionsPageState extends ConsumerState<TransactionsPage> {
  late LedgerTab tab = widget.tabs.first;
  YearMonth month = LocalDay.today().yearMonth;
  TransactionFilter filter = const TransactionFilter();
  LocalDay? selectedDay;
  String search = '';
  bool searching = false;
  bool scanning = false;

  /// 밀어서 지운 거래: DB에서 지워져 목록이 다시 올 때까지 바로 숨긴다(Dismissible은 즉시 빠져야 한다).
  final dismissed = <String>{};
  final quickController = TextEditingController();
  final searchController = TextEditingController();
  final quickFocus = FocusNode();

  /// 되돌리기 안내를 입력줄 위에 띄우려고 높이를 잰다.
  final quickBarKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (widget._single) return;
    SharedPreferences.getInstance().then((prefs) {
      final saved = LedgerTab.fromName(prefs.getString('ledgerTab'));
      if (mounted) setState(() => tab = widget.tabs.contains(saved) ? saved : widget.tabs.first);
    });
  }

  @override
  void dispose() {
    quickController.dispose();
    searchController.dispose();
    quickFocus.dispose();
    super.dispose();
  }

  void _setTab(LedgerTab value) {
    if (!widget.tabs.contains(value)) return;
    setState(() => tab = value);
    if (widget._single) return;
    SharedPreferences.getInstance().then((p) => p.setString('ledgerTab', value.name));
  }

  void _setMonth(YearMonth value) => setState(() {
        month = value;
        selectedDay = null;
      });

  /// 달력에서 고른 날, 아니면 보고 있는 달이 이번 달이면 오늘, 아니면 그달 1일.
  LocalDay get defaultDay {
    if (tab == LedgerTab.calendar && selectedDay != null) return selectedDay!;
    final today = LocalDay.today();
    return month.contains(today) ? today : month.firstDay;
  }

  bool _matchesSearch(Txn item, LedgerSnapshot snap) {
    final query = search.trim().toLowerCase();
    if (query.isEmpty) return true;
    return item.content.toLowerCase().contains(query) ||
        item.memo.toLowerCase().contains(query) ||
        (snap.categoryById[item.categoryId]?.name.toLowerCase().contains(query) ?? false);
  }

  /// 입력 화면. 저장했으면 true(지웠거나 그냥 닫았으면 아니다). 저장하면 짧게 알린다(어디 들어갔는지 확인할 수 있게).
  Future<bool> _openEditor({Txn? item, TransactionPrefill? prefill, ReceiptScan? scan, bool keepReceiptPhoto = false}) async {
    // '저장하고 계속 입력'으로 적다가 그냥 닫아도 저장한 것이다(그때의 알림은 입력 화면이 띄웠다).
    var any = false;
    final saved = await Navigator.push(
      context,
      MaterialPageRoute<bool>(
          builder: (_) => TransactionEditorPage(item: item, prefill: prefill, scan: scan, keepReceiptPhoto: keepReceiptPhoto, onSaved: () => any = true), fullscreenDialog: true),
    );
    if (saved == true && mounted) showTopNotice(context, tr(context, '저장했습니다'));
    return any;
  }

  /// 밀어서 지우기: 바로 숨기고 4초 동안 되돌릴 수 있게 한 뒤 실제로 지운다.
  void _dismiss(Txn item) {
    HapticFeedback.mediumImpact();
    setState(() => dismissed.add(item.id));
    // 되돌리기 시간이 끝날 때 이 화면이 이미 닫혔을 수 있다: 저장소·안내 창구를 미리 잡아 둔다.
    final repo = ref.read(repositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    final failed = tr(context, '삭제하지 못했습니다: %@', ['']);
    showUndoMessage(
      context,
      tr(context, '삭제했습니다'),
      above: quickBarKey.currentContext?.size?.height ?? 0,
      onUndo: () {
        if (mounted) setState(() => dismissed.remove(item.id));
      },
      // 성공하면 그대로 둔다(지운 id라 다시 나올 일이 없고, 목록이 늦게 와도 깜빡이지 않는다). 실패하면 되살린다.
      onCommit: () => repo.deleteTransactions([item.id]).catchError((Object e) {
        HapticFeedback.heavyImpact();
        if (mounted) setState(() => dismissed.remove(item.id));
        messenger.showSnackBar(SnackBar(content: Text('$failed$e')));
      }),
    );
  }

  Future<void> _delete(Txn item) async {
    // 첨부 사진 기록·파일도 저장소가 함께 지운다.
    await ref.read(repositoryProvider).deleteTransactions([item.id]);
  }

  /// 카드 문자 한 건: 승인 취소면 원래 승인을 지울지 묻고, 이미 기록한 문자면 알린다. 아니면 입력 화면.
  Future<void> _openMessage(MessageDraft draft) async {
    final snap = ref.read(snapshotProvider).value;
    final items = ref.read(allTransactionsProvider).value;
    if (snap == null || items == null) return;
    final matching = await MessageMatching.load();
    if (!mounted) return;
    final day = draft.day ?? LocalDay.today();
    final accountId = MessageAccountMatcher.match(draft, MessageMatching.candidates(snap.accounts));
    if (matching.isDuplicate(draft, day, accountId, items)) {
      final add = await confirmDialog(
        context,
        title: tr(context, '이미 기록된 거래입니다'),
        message: tr(context, '같은 문자이거나 같은 날·금액·계좌의 거래가 이미 있습니다. %@',
            [formatMoney(context, Money(draft.amount, draft.currency))]),
        confirm: tr(context, '그래도 추가'),
      );
      if (add && mounted) await _openEditor(prefill: TransactionPrefill.fromMessage(context, draft, snap.accounts));
      return;
    }
    final approval = MessageMatching.approval(draft, day, accountId, items, accounts: snap.accountById);
    if (approval != null) {
      final choice = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(tr(c, '승인 취소')),
          content: Text(tr(c, '원래 승인 거래(%@)를 지울까요? 지우면 지출과 예산 사용액에서 빠집니다.', [describeTxn(c, snap, approval)])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: Text(tr(c, '취소'))),
            TextButton(onPressed: () => Navigator.pop(c, 'income'), child: Text(tr(c, '수입으로 기록'))),
            DestructiveButton(onPressed: () => Navigator.pop(c, 'delete'), label: tr(c, '원래 거래 지우기')),
          ],
        ),
      );
      if (!mounted) return;
      if (choice == 'delete') {
        await _delete(approval);
        await matching.rememberCancellation(draft.original);
      } else if (choice == 'income') {
        await _openEditor(prefill: TransactionPrefill.fromMessage(context, draft, snap.accounts));
      }
      return;
    }
    await _openEditor(prefill: TransactionPrefill.fromMessage(context, draft, snap.accounts));
  }

  /// "커피 4,000원" → 금액·내용을 채운 입력 화면.
  Future<void> _submitQuick() async {
    final text = quickController.text.trim();
    if (text.isEmpty) return;
    // 입력칸은 저장한 뒤에 비운다: 입력 화면에서 취소하면 쓴 글이 그대로 남아 고쳐 다시 보낼 수 있다.
    final message = CardMessageParser.parse(text, today: LocalDay.today());
    if (message != null && CardMessageParser.looksLikeAlert(text)) {
      // 카드 문자는 여러 갈래(중복 확인·승인 취소)라 저장 여부를 하나로 알 수 없다: 넘긴 순간 비운다(전과 같다).
      quickController.clear();
      await _openMessage(message);
      return;
    }
    final fill = TransactionPrefill(day: defaultDay);
    final parsed = QuickEntryParser.parse(text);
    if (parsed != null) {
      fill
        ..amount = parsed.amount
        ..currency = parsed.currency
        ..content = parsed.content;
    } else {
      fill.content = text;
    }
    if (await _openEditor(prefill: fill) && mounted && quickController.text.trim() == text) quickController.clear();
  }

  /// + 단추: 입력줄에 쓴 글이 있으면 그 내용으로(Enter 와 같다), 없으면 빈 입력 화면.
  Future<void> _addPressed() async {
    quickFocus.unfocus();
    if (quickController.text.trim().isNotEmpty) return _submitQuick();
    await _openEditor(prefill: TransactionPrefill(day: defaultDay));
  }

  /// 복사해 둔 카드 문자: 한 건이면 바로 입력 화면, 여러 건이면 모아서 붙여넣기 화면.
  Future<void> _pasteFromClipboard() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    final drafts = CardMessageParser.parseMany(text, today: LocalDay.today());
    if (!mounted) return;
    if (drafts.length == 1) {
      await _openMessage(drafts.first);
    } else {
      await _openPaste(text);
    }
  }

  Future<void> _openPaste(String text) => Navigator.push(
      context, MaterialPageRoute<bool>(builder: (_) => MessagePastePage(initialText: text), fullscreenDialog: true));

  Future<void> _scanReceipt(String source) async {
    try {
      final data = await pickImages(context, source: source, multiple: false);
      if (data.isEmpty) return;
      setState(() => scanning = true);
      final scan = await ReceiptScanner.scan(data.first);
      final keepPhoto = await ReceiptPhotoChoice.load();
      if (!mounted) return;
      setState(() => scanning = false);
      await _openEditor(scan: scan, keepReceiptPhoto: keepPhoto);
    } on ReceiptScanException {
      if (mounted) _scanError(tr(context, '사진을 열 수 없습니다.'));
    } catch (e) {
      debugPrint('receipt scan failed: $e');
      if (mounted) _scanError(tr(context, '다시 시도하거나 거래를 직접 입력해 주세요. 카메라나 사진 권한이 꺼져 있는지도 확인해 주세요.'));
    } finally {
      if (mounted) setState(() => scanning = false);
    }
  }

  void _scanError(String message) => showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(tr(c, '영수증을 읽지 못했습니다')),
          content: Text(message),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(tr(c, '확인')))],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final allItems = ref.watch(allTransactionsProvider);
    final pending = ref.watch(pendingCancellationsProvider).value ?? const [];
    final refunds = ref.watch(refundPendingProvider).value ?? const [];
    final billings = ref.watch(billingPendingProvider).value ?? const [];
    final budgets = ref.watch(budgetsProvider).value ?? const [];
    final snapValue = ref.watch(snapshotProvider);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyN, meta: true): () => _openEditor(prefill: TransactionPrefill(day: defaultDay)),
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () => _openEditor(prefill: TransactionPrefill(day: defaultDay)),
      },
      child: Focus(
        autofocus: isDesktop && !widget._single,
        child: Scaffold(
          appBar: AppBar(
            titleSpacing: 0,
            title: searching
                ? TextField(
                    controller: searchController,
                    autofocus: true,
                    decoration: InputDecoration(hintText: tr(context, '내용·메모 검색'), border: InputBorder.none),
                    onChanged: (v) => setState(() => search = v),
                  )
                : Center(
                    child: tab == LedgerTab.monthly
                        ? YearPicker(year: month.year, onChanged: (y) => _setMonth(YearMonth(y, month.month)))
                        : MonthPicker(month: month, onChanged: _setMonth),
                  ),
            actions: [
              IconButton(
                tooltip: tr(context, '검색'),
                icon: Icon(searching ? Icons.close : Icons.search),
                onPressed: () => setState(() {
                  searching = !searching;
                  if (!searching) {
                    search = '';
                    searchController.clear();
                  }
                }),
              ),
              IconButton(
                tooltip: tr(context, '필터'),
                icon: Icon(filter.isActive ? Icons.filter_alt : Icons.filter_alt_outlined),
                onPressed: () async {
                  final result = await Navigator.push(context,
                      MaterialPageRoute<TransactionFilter>(builder: (_) => TransactionFilterPage(initial: filter), fullscreenDialog: true));
                  if (result != null) setState(() => filter = result);
                },
              ),
            ],
          ),
          body: Column(children: [
            Expanded(
              child: switch ((snapValue, allItems)) {
                (AsyncData(value: final snap), AsyncData(value: final items)) => _body(context, snap, items, pending, refunds, billings, budgets),
                (AsyncError(:final error), _) || (_, AsyncError(:final error)) => Center(child: Text('$error')),
                _ => const Center(child: CircularProgressIndicator()),
              },
            ),
            _QuickEntryBar(
              key: quickBarKey,
              controller: quickController,
              focusNode: quickFocus,
              onSubmit: _submitQuick,
              onPaste: _pasteFromClipboard,
              scanning: scanning,
              onReceipt: _scanReceipt,
              onAdd: _addPressed,
            ),
          ]),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, LedgerSnapshot snap, List<Txn> items, List<Txn> pending, List<Txn> refunds, List<Txn> billings,
      List<Budget> budgets) {
    final range = tab == LedgerTab.monthly ? DayRange(YearMonth(month.year, 1).firstDay, YearMonth(month.year, 12).lastDay) : DayRange.month(month);
    final matching =
        items.where((t) => !dismissed.contains(t.id) && filter.matches(t, snap) && _matchesSearch(t, snap)).toList();
    final periodItems = matching.where((t) => range.contains(t.day)).toList();
    final summary = snap.calculator.summarize(snap.records(periodItems), range);
    final small = Theme.of(context).textTheme.bodySmall;

    void edit(Txn t) => _openEditor(item: t);

    final children = <Widget>[
      if (!widget._single) ...const [AnalyticsConsentCard(), HeardFromCard()],
      if (pending.isNotEmpty) ...[
        ListTile(
          leading: const Icon(Icons.feedback_outlined, color: Colors.orange),
          title: Text(tr(context, '확인할 승인 취소 %lld건', [pending.length]), style: const TextStyle(color: Colors.orange)),
          onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PendingCancellationsPage())),
        ),
        SectionFooter(tr(context, '단축어로 받은 승인 취소 문자입니다. 확인해야 원래 거래를 지웁니다.')),
      ],
      if (billings.isNotEmpty && !widget._single)
        ListTile(
          key: const Key('ledger.billingPending'),
          leading: const Icon(Icons.hourglass_bottom, color: Colors.indigo),
          title: Text(tr(context, '청구 전 해외 결제 %lld건', [billings.length])),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const BillingPendingPage())),
        ),
      if (refunds.isNotEmpty && !widget._single)
        ListTile(
          key: const Key('ledger.refundPending'),
          leading: const Icon(Icons.currency_exchange, color: Colors.teal),
          title: Text(tr(context, '환급 예정 %lld건', [refunds.length])),
          trailing: Text(refundTotals(refunds, snap).map((m) => formatMoney(context, m)).join(' · '),
              style: const TextStyle(color: Colors.teal)),
          onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const RefundPendingPage())),
        ),
      if (!widget._single)
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        child: SegmentedButton<LedgerTab>(
          showSelectedIcon: false,
          // 긴 언어(러시아어 «Календарь» 등)에서 단어 중간이 잘리지 않게 한 줄로 두고 칸에 맞춰 줄인다
          segments: [
            for (final t in widget.tabs)
              ButtonSegment(value: t, label: FittedBox(fit: BoxFit.scaleDown, child: Text(tr(context, t.titleKey), maxLines: 1, softWrap: false))),
          ],
          selected: {tab},
          onSelectionChanged: (s) => _setTab(s.first),
        ),
      ),
      Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 4), child: SummaryCells(summary: summary)),
      if (filter.isActive)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            Icon(Icons.filter_alt, size: 16, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 4),
            Expanded(child: Text(tr(context, '필터 적용 중'), style: small?.copyWith(color: Theme.of(context).colorScheme.primary))),
            TextButton(onPressed: () => setState(() => filter = const TransactionFilter()), child: Text(tr(context, '해제'))),
          ]),
        ),
      if (summary.missingRates.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(children: [
            const Icon(Icons.warning_amber, size: 16, color: Colors.orange),
            const SizedBox(width: 4),
            Expanded(
              child: Text(tr(context, '환율이 없는 거래 %lld건은 합계에서 빠졌습니다', [summary.missingRates.length]),
                  style: small?.copyWith(color: Colors.orange)),
            ),
          ]),
        ),
      const Divider(height: 16),
      ...switch (tab) {
        LedgerTab.daily => dailySections(context, snap, periodItems, onEdit: edit, onDelete: _dismiss),
        LedgerTab.calendar => [
            CalendarSection(month: month, items: periodItems, snap: snap, selectedDay: selectedDay, onSelect: (d) => setState(() => selectedDay = d)),
            // 고른 날의 목록: 날짜를 바꾸면 짧게 겹쳐 바뀐다(뚝 끊기지 않게). '동작 줄이기' 설정이면 바로 바꾼다.
            AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 180),
              child: selectedDay != null && month.contains(selectedDay!)
                  ? Column(
                      key: ValueKey(selectedDay),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 8),
                        ...dailySections(context, snap, periodItems.where((t) => t.day == selectedDay).toList(),
                            onEdit: edit, onDelete: _dismiss),
                        ListTile(
                          leading: const Icon(Icons.add),
                          title: Text(tr(context, '%@에 추가', [dayTitle(context, selectedDay!)])),
                          onTap: () => _openEditor(prefill: TransactionPrefill(day: selectedDay)),
                        ),
                      ],
                    )
                  : const SizedBox.shrink(key: ValueKey('none')),
            ),
            // Mac·Windows 달력 화면: 휴대폰의 요약 탭 내용(계좌 종류별 지출·예산)을 달력 아래에 둔다. 위쪽에서 고른 달을 따른다.
            if (widget._single) ...[
              const Divider(height: 32),
              Padding(
                key: const Key('calendar.monthSummary'),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(tr(context, '월 요약'),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
              ),
              ...summarySections(context, snap,
                  month: month,
                  items: periodItems,
                  budgetItems: items.where((t) => month.contains(t.day)).toList(),
                  budgets: budgets,
                  spendingTitle: '계좌 종류별 지출'),
            ],
          ],
        LedgerTab.monthly => monthlySection(context, snap, month.year, matching, (picked) {
            _setMonth(picked);
            _setTab(LedgerTab.daily);
          }),
        LedgerTab.summary => summarySections(context, snap,
            month: month, items: periodItems, budgetItems: items.where((t) => month.contains(t.day)).toList(), budgets: budgets),
      },
    ];

    if (tab == LedgerTab.daily && periodItems.isEmpty) {
      children.add(Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 48),
        child: Column(children: [
          Icon(Icons.inbox_outlined, size: 48, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 8),
          Text(tr(context, '거래가 없습니다'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(tr(context, '아래 입력줄에 "커피 4,000원"처럼 적거나 + 버튼을 누르세요.'), textAlign: TextAlign.center, style: small),
        ]),
      ));
    }
    // 넓은 화면(iPad·Mac): 자산 화면처럼 가운데 일정 폭으로 모은다. 목록은 화면 끝까지 스크롤된다.
    return CenteredListView(maxWidth: ledgerMaxWidth, bottom: 16, children: children);
  }
}

/// 넓은 화면에서 거래 화면(탭·합계·목록·입력줄)의 최대 폭. 자산 화면과 같다.
const ledgerMaxWidth = 760.0;

/// 화면 아래 입력줄: "커피 4,000원" 입력 · 문자 붙여넣기 · 영수증 · 추가.
/// 새 거래를 적는 방법은 모두 여기에 두고, 위쪽 막대에는 찾기(검색·필터)만 둔다.
class _QuickEntryBar extends StatelessWidget {
  const _QuickEntryBar({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onSubmit,
    required this.onPaste,
    required this.scanning,
    required this.onReceipt,
    required this.onAdd,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onSubmit;
  final VoidCallback onPaste;

  /// 영수증을 읽는 중.
  final bool scanning;

  /// 영수증 사진을 가져올 곳: camera · photos · files.
  final ValueChanged<String> onReceipt;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: ledgerMaxWidth),
          child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) {
                  onSubmit();
                  focusNode.unfocus();
                },
                decoration: InputDecoration(
                  hintText: tr(context, '커피 4,000원'),
                  isDense: true,
                  filled: true,
                  fillColor: scheme.surfaceContainerHighest,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                ),
              ),
            ),
            IconButton(tooltip: tr(context, '복사한 카드 문자 붙여넣기'), icon: const Icon(Icons.content_paste), onPressed: onPaste),
            if (scanning)
              const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))
            else
              PopupMenuButton<String>(
                tooltip: tr(context, '영수증'),
                icon: ReceiptCameraIcon(background: scheme.surfaceContainer),
                onSelected: onReceipt,
                itemBuilder: (c) => [
                  if (cameraAvailable)
                    PopupMenuItem(value: 'camera', child: ListTile(leading: const Icon(Icons.photo_camera_outlined), title: Text(tr(c, '영수증 촬영')))),
                  PopupMenuItem(value: 'photos', child: ListTile(leading: const Icon(Icons.photo_outlined), title: Text(tr(c, '사진에서 선택')))),
                  PopupMenuItem(value: 'files', child: ListTile(leading: const Icon(Icons.folder_outlined), title: Text(tr(c, '파일에서 선택')))),
                ],
              ),
            IconButton.filled(
              tooltip: tr(context, '거래 추가'),
              style: IconButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
              icon: const Icon(Icons.add),
              onPressed: onAdd,
            ),
          ]),
          ),
          ),
        ),
      ),
    );
  }
}
