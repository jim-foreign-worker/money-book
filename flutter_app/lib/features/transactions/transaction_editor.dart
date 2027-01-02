import 'package:decimal/decimal.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/currency_code.dart';
import '../../core/local_day.dart';
import '../../core/messages/card_message_parser.dart';
import '../../core/money.dart';
import '../../core/receipt/receipt_parser.dart';
import '../../core/rates/exchange_rate_table.dart';
import '../../core/records.dart';
import '../../data/account_usage.dart';
import '../../data/card_bills.dart' show todayProvider;
import '../../data/content_suggestions.dart';
import '../../data/ledger_snapshot.dart';
import '../../data/message_matching.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repository.dart';
import '../../l10n/tr.dart';
import '../../services/photo_tools.dart';
import '../../services/rate_sync.dart';
import '../../services/receipt_scanner.dart';
import '../../services/analytics.dart';
import '../../ui/components.dart';
import '../../ui/amount_input.dart';
import '../../ui/day_picker.dart';
import '../../ui/search_picker.dart';
import '../../ui/suggest_field.dart';
import '../../ui/top_notice.dart';
import '../settings/categories_page.dart';
import '../settings/recurring_page.dart';
import 'attachments.dart';
import 'category_grid.dart';
import 'receipt_scan_button.dart';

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
    this.original,
    this.billingPending = false,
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

  /// 해외 결제: 결제한 외화 금액. [amount] 는 계좌 통화 금액이다.
  Money? original;
  bool billingPending;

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
  const TransactionEditorPage({super.key, this.item, this.prefill, this.scan, this.keepReceiptPhoto = false, this.onSaved})
      : embedded = false;

  /// 휴대폰의 첫 화면('입력' 탭): 닫히지 않고, 저장하면 비워서 다음 거래를 기다린다. 분류는 칸으로 늘어놓는다.
  const TransactionEditorPage.tab({super.key})
      : item = null,
        prefill = null,
        scan = null,
        keepReceiptPhoto = false,
        onSaved = null,
        embedded = true;

  final bool embedded;

  final Txn? item;
  final TransactionPrefill? prefill;

  /// 영수증에서 읽은 값으로 새 거래를 채울 때.
  final ReceiptScan? scan;

  /// [scan] 의 사진을 저장하는 상태로 열지([ReceiptPhotoChoice]). 화면의 스위치로 바꾼다.
  final bool keepReceiptPhoto;

  /// 저장할 때마다 부른다. '저장하고 계속 입력'은 화면을 닫지 않으므로, 하나라도 저장했는지는 이것으로 안다.
  final VoidCallback? onSaved;

  @override
  ConsumerState<TransactionEditorPage> createState() => _TransactionEditorPageState();
}

class _TransactionEditorPageState extends ConsumerState<TransactionEditorPage> {
  /// 사용 통계용 입력 경로: 영수증 · 카드 문자 · 입력줄(금액·내용이 채워져 옴) · 직접(+ 버튼).
  String get _source {
    final p = widget.prefill;
    if (continued) return 'manual';
    if (widget.scan != null) return 'receipt';
    if (sourceMessage.isNotEmpty) return 'message';
    if (p != null && (p.amount != null || p.content.isNotEmpty)) return 'quick';
    return 'manual';
  }

  TransactionKind kind = TransactionKind.expense;
  LocalDay day = LocalDay.today();
  final amountController = TextEditingController();
  final amountFocus = FocusNode();

  /// 금액 말고 숫자 키패드가 나오는 칸들. 키패드에는 닫는 단추가 없어 이 칸들에도 '완료' 줄을 보인다.
  final billedFocus = FocusNode(), incomingFocus = FocusNode(), rateFocus = FocusNode(), feeFocus = FocusNode();
  late final numberFocuses = [amountFocus, billedFocus, incomingFocus, rateFocus, feeFocus];
  final incomingController = TextEditingController();
  final contentController = TextEditingController();
  final memoController = TextEditingController();
  final tagsController = TextEditingController();

  /// 이체: 은행 고시 환율(1 [rateUnit] = ? 상대 통화)과 수수료.
  final rateController = TextEditingController();
  final feeController = TextEditingController();
  CurrencyCode? rateUnit;

  /// 수수료가 입금 계좌에서 빠졌는가(아니면 출금 계좌).
  bool feeFromCounter = false;

  /// 입금액을 환율로 채웠는가(직접 고치면 false: 그 뒤로는 덮어쓰지 않는다).
  bool incomingFromRate = false;
  String? accountId;

  /// 계좌가 정해져 왔거나 직접 골랐는가(아니면 구분을 바꿀 때 자주 쓰는 계좌로 다시 고른다).
  bool accountChosen = false;

  /// 직접 고른(또는 입력줄·영수증에서 온) 통화. 계좌의 통화와 다르면 해외 결제다([foreignOf]).
  CurrencyCode? currencyPick;

  /// 해외 결제: 계좌 통화로 청구되는 금액, 환율로 채웠는가(직접 고치면 false), 아직 예상 금액인가.
  final billedController = TextEditingController();
  bool billedFromRate = true;
  bool billingPending = false;
  (CurrencyCode?, CurrencyCode?) _foreignPair = (null, null);
  String? counterAccountId;
  String? categoryId;

  /// 분류를 직접 골랐는가(아니면 내용에 맞춰 전에 쓴 분류를 고른다).
  bool categoryChosen = false;

  /// 지금 분류를 정해 준 내용.
  String? categoryFrom;

  /// '저장하고 계속 입력'으로 이어서 적는 중인가(영수증·빠른 입력에서 온 값은 첫 거래의 것이다).
  bool continued = false;
  bool repeatMonthly = false;

  /// 환급 예정(지출만): 돈은 나갔지만 나중에 돌려받을 지출.
  bool refundPending = false;
  List<EditorPhoto> photos = [];
  String sourceMessage = '';
  bool loaded = false;

  /// '입력' 탭의 스크롤(저장하면 맨 위로 돌아간다).
  final scroll = ScrollController();
  bool saving = false;

  @override
  void initState() {
    super.initState();
    // 숫자 칸에 있을 때만 키패드 위에 통화와 '완료' 줄을 보인다.
    for (final f in numberFocuses) {
      f.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final f in numberFocuses) {
      f.dispose();
    }
    scroll.dispose();
    for (final c in [amountController, incomingController, contentController, memoController, tagsController, rateController, feeController, billedController]) {
      c.dispose();
    }
    super.dispose();
  }

  /// 자주 쓰는 계좌를 셀 거래(새 거래일 때만 채운다).
  List<Txn> history = const [];

  ContentSuggestions? _suggestions;
  (List<Txn>, TransactionKind)? _suggestionsOf;

  /// 지난 거래의 내용과 분류(거래가 바뀌거나 구분을 바꿀 때만 다시 모은다).
  ContentSuggestions suggestions(LedgerSnapshot snap) {
    final items = ref.read(allTransactionsProvider).value ?? const <Txn>[];
    final now = (items, kind);
    if (_suggestions == null || !identical(_suggestionsOf?.$1, items) || _suggestionsOf?.$2 != kind) {
      _suggestionsOf = now;
      _suggestions = ContentSuggestions(items, kind, hasCategory: (id) => snap.categoryById[id]?.kind == kind);
    }
    return _suggestions!;
  }

  /// 전에 쓴 내용이면 그때의 분류를 고른다. 뒤에 말을 덧붙이는 동안은 그대로 두고, 다른 말이 되면 되돌린다.
  void _matchCategory(LedgerSnapshot snap) {
    if (categoryChosen || kind == TransactionKind.transfer) return;
    final content = contentController.text.trim(), known = suggestions(snap).categoryOf(content);
    if (known != null) {
      categoryId = known;
      categoryFrom = content;
    } else if (categoryFrom != null && !content.startsWith(categoryFrom!)) {
      categoryId = null;
      categoryFrom = null;
    }
  }

  String? _frequent(LedgerSnapshot snap, CurrencyCode? currency) => frequentAccountId(snap, history,
      kind: kind, currency: currency, today: LocalDay.today(), userId: ref.read(repositoryProvider).userId);

  void _load(LedgerSnapshot snap) {
    if (loaded) return;
    loaded = true;
    final item = widget.item;
    if (item == null) {
      CurrencyCode? currency;
      Money? original;
      var pending = false;
      final prefill = widget.prefill;
      if (prefill != null) {
        kind = prefill.kind;
        if (prefill.day != null) day = prefill.day!;
        if (prefill.amount != null) amountController.text = AmountSeparators.of(context).format(prefill.amount!);
        if (prefill.accountId != null && snap.accountById.containsKey(prefill.accountId)) {
          accountId = prefill.accountId;
          accountChosen = true;
        }
        currency = prefill.currency;
        original = prefill.original;
        pending = prefill.billingPending;
        contentController.text = prefill.content;
        memoController.text = prefill.memo;
        sourceMessage = prefill.sourceMessage;
      }
      final scan = widget.scan;
      if (scan != null) {
        // 글자를 못 읽는 기기에서는 사진을 붙이는 것이 전부라 늘 붙인다.
        if (widget.keepReceiptPhoto || !scan.ocrAvailable) photos = [EditorPhoto(prepared: scan.photo, isReceipt: true)];
        final draft = scan.draft;
        kind = TransactionKind.expense;
        if (draft.day != null) day = draft.day!;
        if (draft.amount != null) amountController.text = AmountSeparators.of(context).format(draft.amount!);
        currency = draft.currency;
        contentController.text = draft.merchant ?? '';
      }
      // 그 통화의 계좌가 없으면 통화와 상관없이 자주 쓰는 계좌.
      accountId ??= _frequent(snap, currency) ?? _frequent(snap, null);
      // 통화가 다른 계좌면 해외 결제로 본다(예: 원화 카드뿐인데 "커피 5달러").
      currencyPick = currency;
      if (original != null) {
        _loadOriginal(snap, original, amount ?? Decimal.zero, pending);
      } else {
        _syncForeign(snap);
      }
      _matchCategory(snap);
      return;
    }
    kind = item.kind;
    day = item.day;
    amountController.text = AmountSeparators.of(context).format(item.amount);
    accountId = item.accountId;
    accountChosen = true;
    counterAccountId = item.counterAccountId;
    incomingController.text = item.incomingAmount == null ? '' : AmountSeparators.of(context).format(item.incomingAmount!);
    categoryId = item.categoryId;
    categoryChosen = item.categoryId != null;
    contentController.text = item.content;
    memoController.text = item.memo;
    tagsController.text = item.tags.join(', ');
    sourceMessage = item.sourceMessage;
    refundPending = item.refundPending;
    if (item.original != null) _loadOriginal(snap, item.original!, item.amount, item.billingPending);
    if (item.quotedRate != null) {
      rateController.text = AmountSeparators.of(context).format(item.quotedRate!);
      rateUnit = item.quotedRateUnit;
    }
    if (item.kind == TransactionKind.transfer) {
      ref.read(repositoryProvider).feeOf(item.id).then((fee) {
        if (fee == null || !mounted) return;
        setState(() {
          feeController.text = AmountSeparators.of(context).format(fee.amount);
          feeFromCounter = fee.accountId == item.counterAccountId;
        });
      });
    }
    ref.read(repositoryProvider).watchAttachments(item.id).first.then((list) {
      if (mounted) setState(() => photos = [for (final a in list) EditorPhoto(existing: a, isReceipt: a.isReceipt)]);
    });
  }

  // ───────── 해외 결제 ─────────

  /// 계좌와 다른 통화로 결제하는 중이면 그 통화. 이체는 두 계좌의 통화로 정해지므로 없다.
  CurrencyCode? foreignOf(LedgerSnapshot snap) {
    final account = snap.accountById[accountId];
    return kind == TransactionKind.transfer || account == null || currencyPick == account.currency ? null : currencyPick;
  }

  Decimal? get billed => AmountSeparators.of(context).parse(billedController.text)?.abs();

  /// 장부에 적는 금액(계좌 통화). 해외 결제면 청구 금액.
  Decimal? ledgerAmount(LedgerSnapshot snap) => foreignOf(snap) == null ? amount : billed;

  void _loadOriginal(LedgerSnapshot snap, Money original, Decimal billedAmount, bool pending) {
    currencyPick = original.currency;
    amountController.text = AmountSeparators.of(context).format(original.amount);
    billedController.text = AmountSeparators.of(context).format(billedAmount);
    billingPending = pending;
    billedFromRate = pending;
    _foreignPair = (foreignOf(snap), snap.accountById[accountId]?.currency);
  }

  /// 통화·계좌·구분이 바뀐 뒤: 통화 짝이 달라졌으면 청구 금액을 새로 계산한다.
  void _syncForeign(LedgerSnapshot snap) {
    final foreign = foreignOf(snap), currency = snap.accountById[accountId]?.currency;
    if (_foreignPair != (foreign, currency)) {
      _foreignPair = (foreign, currency);
      billedController.clear();
      billedFromRate = true;
      billingPending = foreign != null;
      if (foreign != null && snap.rateTable.rate(from: foreign, to: currency!, on: day) == null) {
        // 처음 쓰는 통화: 환율을 받아 온다. 받으면 화면이 다시 그려지며 채워지고, 못 받으면 직접 넣는다.
        syncRates(ref.read(repositoryProvider), extra: {foreign}).then((_) {}, onError: (_) {});
      }
    }
    _fillBilled(snap);
  }

  /// 계좌나 구분을 바꾼 뒤: 해외 결제가 풀리면 금액 칸의 외화 숫자를 새 계좌의 통화로 저장하지 않게 청구 금액으로 바꾼다.
  /// 새 계좌가 그 외화 계좌면 숫자를 그대로 두고, 둘 다 아닌 통화면 비워서 다시 넣게 한다.
  void _accountOrKindChanged(LedgerSnapshot snap) {
    final account = snap.accountById[accountId];
    if (account == null) return; // 계좌를 다시 고를 때까지 외화·청구 금액을 기억해 둔다
    final (was, ledger) = _foreignPair;
    if (was != null && foreignOf(snap) == null) {
      if (account.currency == ledger) {
        amountController.text = billedController.text;
      } else if (account.currency != was) {
        amountController.clear();
      }
      currencyPick = null;
    }
    _syncForeign(snap);
  }

  /// 거래일 환율로 청구 예상 금액을 채운다(직접 고친 금액은 건드리지 않는다).
  void _fillBilled(LedgerSnapshot snap) {
    final foreign = foreignOf(snap), account = snap.accountById[accountId], a = amount;
    if (foreign == null || account == null || !billedFromRate) return;
    final value = a == null ? null : snap.rateTable.convert(Money(a, foreign), to: account.currency, on: day)?.converted.amount;
    billedController.text = value == null ? '' : AmountSeparators.of(context).format(value.round(scale: account.currency.minorUnits));
  }

  /// 해외 결제의 청구 금액 줄과 청구 전 표시.
  List<Widget> _foreignFields(BuildContext context, LedgerSnapshot snap, Account account, CurrencyCode foreign) {
    final a = amount, b = billed, theme = Theme.of(context);
    final note = a == null || a <= Decimal.zero
        ? null
        : b == null || b <= Decimal.zero
            ? tr(context, '환율이 없어 계산하지 못했습니다. 청구 금액을 직접 넣어 주세요.')
            : tr(context, '환율 1 %@ = %@ %@', [foreign.code, formatRate(context, decimalDivide(b, a)), account.currency.code]);
    return [
      _row(context, tr(context, billingPending ? '청구 예상' : '청구 금액'), TextField(
        key: const Key('editor.billed'),
        controller: billedController,
        focusNode: billedFocus,
        style: _valueStyle(context),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [AmountInputFormatter(AmountSeparators.of(context))],
        decoration: _decoration(
          suffixIcon: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Center(widthFactor: 1, child: Text(account.currency.code, style: theme.textTheme.titleSmall)),
          ),
        ),
        // 직접 넣으면 실제 청구 금액으로 본다(아래 스위치로 되돌릴 수 있다).
        onChanged: (_) => setState(() {
          billedFromRate = false;
          billingPending = false;
        }),
      )),
      if (note != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Text(note, key: const Key('editor.foreignRate'), style: theme.textTheme.bodySmall),
          ),
        ),
      SwitchListTile(
        key: const Key('editor.billingPending'),
        contentPadding: EdgeInsets.zero,
        title: Text(tr(context, '청구 전')),
        subtitle: Text(tr(context, '예상 금액으로 계산해 두고, 카드사 청구 금액이 나오면 고칩니다.')),
        value: billingPending,
        onChanged: (v) => setState(() => billingPending = v),
      ),
    ];
  }

  Decimal? get amount => AmountSeparators.of(context).parse(amountController.text)?.abs();
  Decimal? get incomingAmount => AmountSeparators.of(context).parse(incomingController.text)?.abs();
  Decimal? get quotedRate {
    final r = AmountSeparators.of(context).parse(rateController.text)?.abs();
    return r == null || r == Decimal.zero ? null : r;
  }

  Decimal? get fee => AmountSeparators.of(context).parse(feeController.text)?.abs();

  /// 환율을 "1 A = r B" 로 적을 때의 A. 한 단위가 더 비싼 통화(1 USD = 1,380 KRW 처럼 1보다 큰 숫자가 되게).
  CurrencyCode rateUnitFor(LedgerSnapshot snap, Account from, Account to) {
    final chosen = rateUnit;
    if (chosen == from.currency || chosen == to.currency) return chosen!;
    final one = snap.rateTable.convert(Money(Decimal.one, from.currency), to: to.currency, on: day);
    if (one != null) return one.converted.amount >= Decimal.one ? from.currency : to.currency;
    final a = amount, b = incomingAmount;
    if (a != null && b != null && a > Decimal.zero && b > Decimal.zero) return a <= b ? from.currency : to.currency;
    return from.currency;
  }

  /// 환율로 입금액을 채운다(직접 고친 입금액은 건드리지 않는다).
  void fillIncomingFromRate(LedgerSnapshot snap, {bool force = false}) {
    final from = snap.accountById[accountId], to = snap.accountById[counterAccountId];
    final a = amount, r = quotedRate;
    if (from == null || to == null || a == null || r == null || (!force && !incomingFromRate)) return;
    final unit = rateUnitFor(snap, from, to);
    final value = unit == from.currency ? a * r : (a / r).toDecimal(scaleOnInfinitePrecision: 12);
    incomingController.text = AmountSeparators.of(context).format(value.round(scale: to.currency.minorUnits));
    incomingFromRate = true;
  }

  /// 실제로 적용된 환율(1 unit = ? 상대 통화). 두 금액이 다 있어야 한다.
  Decimal? appliedRate(CurrencyCode unit, Account from) {
    final a = amount, b = incomingAmount;
    if (a == null || b == null || a <= Decimal.zero || b <= Decimal.zero) return null;
    return (unit == from.currency ? b / a : a / b).toDecimal(scaleOnInfinitePrecision: 10);
  }

  String formatRate(BuildContext context, Decimal rate) =>
      NumberFormat('#,##0.####', localeOf(context)).format(rate.round(scale: 4).toDouble());

  /// 수수료를 기록할 분류: '수수료'가 있으면 그것, 없으면 '기타'.
  String? feeCategory(BuildContext context, LedgerSnapshot snap) {
    final tops = snap.categories.where((c) => c.kind == TransactionKind.expense && c.parentId == null);
    for (final name in ['수수료', tr(context, '수수료'), '기타', tr(context, '기타')]) {
      final hit = tops.where((c) => c.name == name).firstOrNull;
      if (hit != null) return hit.id;
    }
    return null;
  }

  bool needsIncomingAmount(LedgerSnapshot snap) {
    final a = snap.accountById[accountId], c = snap.accountById[counterAccountId];
    return a != null && c != null && a.currency != c.currency;
  }

  String? validationMessage(BuildContext context, LedgerSnapshot snap) {
    final amount = this.amount;
    if (amount == null || amount <= Decimal.zero) return tr(context, '금액을 입력하세요.');
    if (snap.accountById[accountId] == null) return tr(context, '계좌를 선택하세요.');
    if ((ledgerAmount(snap) ?? Decimal.zero) <= Decimal.zero) return tr(context, '청구 금액을 입력하세요.');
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
  /// [keepOpen]: 저장한 뒤 화면을 닫지 않고 같은 날짜·자산으로 다음 거래를 적는다.
  Future<void> _trySave(LedgerSnapshot snap, {bool keepOpen = false}) async {
    final amount = ledgerAmount(snap), account = snap.accountById[accountId];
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
    await _save(snap, keepOpen: keepOpen);
  }

  Future<void> _save(LedgerSnapshot snap, {required bool keepOpen}) async {
    final amount = ledgerAmount(snap)!, foreign = foreignOf(snap), repo = ref.read(repositoryProvider);
    setState(() => saving = true);
    try {
      final isTransfer = kind == TransactionKind.transfer;
      final cross = isTransfer && needsIncomingAmount(snap);
      final from = snap.accountById[accountId], to = snap.accountById[counterAccountId];
      final draft = TxnDraft(
        quotedRate: cross ? quotedRate : null,
        quotedRateUnit: cross && quotedRate != null && from != null && to != null ? rateUnitFor(snap, from, to) : null,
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
        refundPending: kind == TransactionKind.expense && refundPending,
        original: foreign == null ? null : Money(this.amount!, foreign),
        billingPending: foreign != null && billingPending,
      );
      final id = await repo.saveTransaction(draft, id: widget.item?.id);
      if (widget.item == null) Analytics.instance.transactionAdded(_source);
      if (isTransfer && mounted) {
        final feeAccount = feeFromCounter ? counterAccountId! : accountId!;
        await repo.setTransferFee(id,
            amount: fee,
            accountId: feeAccount,
            day: day,
            categoryId: feeCategory(context, snap),
            content: tr(context, cross ? '환전 수수료' : '이체 수수료'));
      }
      await _savePhotos(repo, id);
      widget.onSaved?.call();
      if (!mounted) return;
      if (widget.item == null && repeatMonthly && !isTransfer) {
        final saved = await repo.transaction(id);
        if (!mounted) return;
        await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => RecurringRuleEditorPage(template: saved)));
      }
      if (!mounted) return;
      HapticFeedback.lightImpact();
      if (!keepOpen) {
        Navigator.pop(context, true);
        return;
      }
      showTopNotice(context, tr(context, '저장했습니다'));
      setState(() => _startNext(snap));
      if (widget.embedded) {
        // 한 건만 적고 다른 탭으로 가는 일이 많다: 키보드를 내리고 맨 위로.
        FocusManager.instance.primaryFocus?.unfocus();
        if (scroll.hasClients) scroll.jumpTo(0);
      } else {
        amountFocus.requestFocus();
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  /// 다음 거래를 적을 준비: 구분·날짜·자산·통화는 두고 나머지를 비운다.
  void _startNext(LedgerSnapshot snap) {
    continued = true;
    accountChosen = true;
    for (final c in [amountController, incomingController, contentController, memoController, tagsController, rateController, feeController, billedController]) {
      c.clear();
    }
    rateUnit = null;
    incomingFromRate = false;
    billedFromRate = true;
    billingPending = foreignOf(snap) != null;
    categoryId = null;
    categoryChosen = false;
    categoryFrom = null;
    repeatMonthly = false;
    refundPending = false;
    photos = [];
    sourceMessage = '';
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
    final go = await confirmDialog(context,
        title: tr(context, '거래 삭제'), message: tr(context, '이 작업은 되돌릴 수 없습니다.'), confirm: tr(context, '삭제'), destructive: true);
    if (!go || !mounted) return;
    // 첨부 사진 기록·파일도 저장소가 함께 지운다.
    await ref.read(repositoryProvider).deleteTransactions([item.id]);
    // 저장이 아니라 지운 것이라 false(부르는 쪽이 "저장했습니다"를 띄우지 않게).
    if (mounted) Navigator.pop(context, false);
  }

  /// 환전: 은행 고시 환율. "1 USD = [    ] KRW", 옆 버튼으로 방향을 바꾼다. 넣으면 입금액을 채운다.
  List<Widget> _rateFields(BuildContext context, LedgerSnapshot snap, Account from, Account to) {
    final unit = rateUnitFor(snap, from, to);
    final other = unit == from.currency ? to.currency : from.currency;
    return [
      _row(context, tr(context, '은행 고시 환율 (선택)'), TextField(
        key: const Key('editor.rate'),
        style: _valueStyle(context),
        controller: rateController,
        focusNode: rateFocus,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [AmountInputFormatter(AmountSeparators.of(context))],
        decoration: _decoration(
          prefix: '1 ${unit.code} = ',
          suffix: other.code,
          suffixIcon: IconButton(
            key: const Key('editor.rateFlip'),
            tooltip: tr(context, '환율 방향 바꾸기'),
            icon: const Icon(Icons.swap_horiz),
            onPressed: () => setState(() {
              final r = quotedRate;
              rateUnit = other;
              if (r != null) {
                rateController.text = AmountSeparators.of(context).format((Decimal.one / r).toDecimal(scaleOnInfinitePrecision: 10).round(scale: 6));
              }
            }),
          ),
        ),
        onChanged: (_) => setState(() => fillIncomingFromRate(snap, force: true)),
      )),
    ];
  }

  /// 실제 적용 환율, 그리고 고시 환율로 받았을 금액과의 차이(환전 비용).
  Widget _rateSummary(BuildContext context, LedgerSnapshot snap, Account from, Account to) {
    final unit = rateUnitFor(snap, from, to);
    final other = unit == from.currency ? to.currency : from.currency;
    final applied = appliedRate(unit, from);
    if (applied == null) return const SizedBox.shrink();
    final lines = [tr(context, '실제 적용 환율: 1 %@ = %@ %@', [unit.code, formatRate(context, applied), other.code])];
    final r = quotedRate, a = amount, b = incomingAmount;
    if (r != null && a != null && b != null) {
      final expected = unit == from.currency ? a * r : (a / r).toDecimal(scaleOnInfinitePrecision: 12);
      final gap = (expected - b).round(scale: to.currency.minorUnits);
      if (gap > Decimal.zero) {
        lines.add(tr(context, '고시 환율보다 %@ 적게 받았습니다 (환전 비용)', [formatMoney(context, Money(gap, to.currency))]));
      } else if (gap < Decimal.zero) {
        lines.add(tr(context, '고시 환율보다 %@ 더 받았습니다', [formatMoney(context, Money(-gap, to.currency))]));
      }
    }
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(lines.join('\n'), key: const Key('editor.rateSummary'), style: Theme.of(context).textTheme.bodySmall),
      ),
    );
  }

  /// 수수료: 금액과, 어느 계좌에서 빠졌는지. 저장하면 이 이체에 딸린 지출로 남는다.
  List<Widget> _feeFields(BuildContext context, Account from, Account? to) {
    final fromCounter = feeFromCounter && to != null;
    final feeAccount = fromCounter ? to : from;
    return [
      _row(context, tr(context, '수수료 (선택)'), TextField(
        key: const Key('editor.fee'),
        style: _valueStyle(context),
        controller: feeController,
        focusNode: feeFocus,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [AmountInputFormatter(AmountSeparators.of(context))],
        decoration: _decoration(suffix: feeAccount.currency.code),
        onChanged: (_) => setState(() {}),
      )),
      if (to != null && (fee ?? Decimal.zero) > Decimal.zero)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: SegmentedButton<bool>(
            key: const Key('editor.feeFrom'),
            segments: [
              ButtonSegment(value: false, label: Text(tr(context, '출금 계좌에서'))),
              ButtonSegment(value: true, label: Text(tr(context, '입금 계좌에서'))),
            ],
            selected: {fromCounter},
            onSelectionChanged: (v) => setState(() => feeFromCounter = v.first),
          ),
        ),
    ];
  }

  /// 한국어에서는 화면 이름과 같은 '자산'으로 부른다. 다른 언어의 '자산'은 칸 이름으로 어색해 '계좌' 번역을 쓴다.
  String _accountLabel(BuildContext context) => localeOf(context).startsWith('ko') ? '자산' : tr(context, '계좌');

  /// 값 글자(모든 칸이 같다).
  TextStyle? _valueStyle(BuildContext context) => Theme.of(context).textTheme.bodyLarge?.copyWith(fontSize: 17);

  /// 값 칸의 모양(모든 칸이 같다). 이름은 [_row] 가 왼쪽에 쓴다.
  InputDecoration _decoration({String? hint, String? prefix, String? suffix, Widget? suffixIcon}) => InputDecoration(
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
        hintText: hint,
        prefixText: prefix,
        suffixText: suffix,
        suffixIcon: suffixIcon,
        suffixIconConstraints: const BoxConstraints(minHeight: 44),
      );

  /// 입력 한 줄: 왼쪽에 이름, 오른쪽에 값. 이름 너비가 같아 값이 한 줄로 맞는다.
  Widget _row(BuildContext context, String label, Widget field) {
    final theme = Theme.of(context);
    return Row(children: [
      SizedBox(
        width: MediaQuery.textScalerOf(context).scale(88).clamp(88, 150).toDouble(),
        child: ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(label, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ),
        ),
      ),
      Expanded(child: Semantics(label: label, child: field)),
    ]);
  }

  /// "2026년 12월 26일 (토)". 다른 칸의 값과 같은 자리·크기로 보여 준다.
  Widget _dateField(BuildContext context, LedgerSnapshot snap) {
    final field = _dateValue(context, snap);
    if (!widget.embedded) return _row(context, tr(context, '날짜'), field);
    Widget step(String label, IconData icon, int by) => IconButton(
        tooltip: tr(context, label), icon: Icon(icon), onPressed: () => _setDay(snap, day.addingDays(by)));
    return _row(context, tr(context, '날짜'), Row(children: [
      Expanded(child: field),
      step('전날', Icons.chevron_left, -1),
      step('다음 날', Icons.chevron_right, 1),
    ]));
  }

  void _setDay(LedgerSnapshot snap, LocalDay value) => setState(() {
        day = value;
        _fillBilled(snap);
      });

  Widget _dateValue(BuildContext context, LedgerSnapshot snap) => InkWell(
          key: const Key('editor.date'),
          onTap: () async {
            final picked = await pickDay(context, day);
            if (picked == null || !mounted) return;
            _setDay(snap, picked);
          },
          child: InputDecorator(
            decoration: _decoration(
              suffixIcon: widget.embedded ? null : Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Icon(Icons.calendar_today_outlined, size: 20, color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
            // 앞뒤 단추와 나란히 있을 때도 날짜가 두 줄로 갈라지지 않게 한다.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(DateFormat.yMMMEd(localeOf(context)).format(day.startDate),
                  style: _valueStyle(context)?.copyWith(fontWeight: FontWeight.w600)),
            ),
          ),
        );

  Widget _accountField(LedgerSnapshot snap, String label, String? value, ValueChanged<String?> onChanged) {
    final visible = snap.accounts.where((a) => !a.isHidden || a.id == value).toList();
    return _row(context, label, SearchPickerField(
      title: label,
      value: value,
      style: _valueStyle(context),
      decoration: _decoration(),
      options: [
        PickerOption(null, tr(context, '선택')),
        for (final a in visible) PickerOption(a.id, '${a.name} (${a.currency.code})'),
      ],
      onChanged: (v) => setState(() => onChanged(v)),
    ));
  }

  Widget _kindPicker(BuildContext context, LedgerSnapshot snap, Account? account) => SegmentedButton<TransactionKind>(
      segments: [
        for (final k in TransactionKind.values) ButtonSegment(value: k, label: Text(tr(context, k.title))),
      ],
      selected: {kind},
      onSelectionChanged: (s) => setState(() {
        kind = s.first;
        if (snap.categoryById[categoryId]?.kind != kind) {
          categoryId = null;
          categoryChosen = false;
          categoryFrom = null;
          _matchCategory(snap);
        }
        // 계좌를 직접 고르지 않았으면 새 구분에서 자주 쓰는 계좌로(통화는 그대로).
        if (!accountChosen) {
          accountId = _frequent(snap, account?.currency) ?? accountId;
          if (counterAccountId == accountId) counterAccountId = null;
        }
        _accountOrKindChanged(snap);
      }),
    );

  /// 쓰는 통화: 기준 통화가 맨 앞, 그다음 자산 화면 순서.
  List<CurrencyCode> _currencies(LedgerSnapshot snap, Account? account) {
    final used = <CurrencyCode>{for (final a in snap.accounts) if (!a.isHidden) a.currency, ?account?.currency, ?foreignOf(snap)};
    return [if (used.contains(snap.baseCurrency)) snap.baseCurrency, ...used.where((c) => c != snap.baseCurrency)];
  }

  /// 통화를 바꾼다. 계좌를 직접 골랐으면 계좌는 두고 해외 결제로 보고, 아니면 그 통화에서 자주 쓰는 계좌로 바꾼다
  /// (그 통화 계좌가 없으면 역시 해외 결제). 이체는 늘 계좌를 바꾼다.
  void _setCurrency(LedgerSnapshot snap, CurrencyCode currency) => setState(() {
        currencyPick = currency;
        if (currency != snap.accountById[accountId]?.currency && (!accountChosen || kind == TransactionKind.transfer)) {
          accountId = _frequent(snap, currency) ?? accountId;
          if (counterAccountId == accountId) counterAccountId = null;
        }
        _syncForeign(snap);
      });

  /// 가진 계좌에 없는 통화(해외 결제) 고르기.
  Future<void> _pickOtherCurrency(LedgerSnapshot snap) async {
    final shown = _currencies(snap, snap.accountById[accountId]);
    final picked = await showDialog<CurrencyCode>(
      context: context,
      builder: (c) => SimpleDialog(title: Text(tr(c, '다른 통화')), children: [
        for (final code in CurrencyCode.common.where((x) => !shown.contains(x)))
          SimpleDialogOption(onPressed: () => Navigator.pop(c, code), child: Text(_currencyLabel(code))),
      ]),
    );
    if (picked == null || !mounted) return;
    _setCurrency(snap, picked);
    amountFocus.requestFocus();
  }

  /// 휴대폰에서 분류를 고르면 입력이 끝난 것이므로 키보드를 내린다. PC 에서는 Tab 으로 이어 가게 그대로 둔다.
  void _closeKeyboard() {
    if (defaultTargetPlatform != TargetPlatform.iOS && defaultTargetPlatform != TargetPlatform.android) return;
    FocusManager.instance.primaryFocus?.unfocus();
  }

  /// 숫자를 넣는 동안 키패드 바로 위에 붙는 줄: 쓰는 통화(금액 칸만)와 '완료'(숫자 키패드에는 닫는 단추가 없다).
  Widget _currencyBar(BuildContext context, LedgerSnapshot snap, Account? account) {
    final scheme = Theme.of(context).colorScheme;
    final current = foreignOf(snap) ?? account?.currency;
    return TextFieldTapRegion(
      child: Material(
        key: const Key('editor.currencyBar'),
        color: scheme.surfaceContainerHighest,
        child: SizedBox(
          height: MediaQuery.textScalerOf(context).scale(48).clamp(48, 72).toDouble(),
          child: Row(children: [
            Expanded(
              child: !amountFocus.hasFocus ? const SizedBox.shrink() : ListView(scrollDirection: Axis.horizontal, children: [
                for (final c in _currencies(snap, account))
                  Semantics(
                    button: true,
                    selected: c == current,
                    child: InkWell(
                      key: ValueKey('editor.currencyBar.${c.code}'),
                      canRequestFocus: false,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        _setCurrency(snap, c);
                      },
                      child: Container(
                        alignment: Alignment.center,
                        constraints: const BoxConstraints(minWidth: 72),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        color: c == current ? scheme.primary : null,
                        child: Text(
                          _currencyLabel(c),
                          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              color: c == current ? scheme.onPrimary : scheme.onSurface),
                        ),
                      ),
                    ),
                  ),
                if (kind != TransactionKind.transfer)
                  TextButton(
                    key: const Key('editor.currencyBar.other'),
                    onPressed: () => _pickOtherCurrency(snap),
                    child: Text(tr(context, '다른 통화')),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: FilledButton.icon(
                key: const Key('editor.keypadDone'),
                style: FilledButton.styleFrom(
                  // 테마 색과 상관없이 iPhone 의 완료 단추처럼 파란색(흰 글자와 대비 4.5 이상).
                  backgroundColor: const Color(0xFF0068D6),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  minimumSize: const Size(48, 40),
                ),
                onPressed: () => FocusManager.instance.primaryFocus?.unfocus(),
                icon: const Icon(Icons.check),
                label: Text(tr(context, '완료'), maxLines: 1),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  /// "₩ KRW". 기호가 따로 없는 통화는 코드만.
  static String _currencyLabel(CurrencyCode c) {
    final symbol = NumberFormat.simpleCurrency(name: c.code).currencySymbol;
    return symbol == c.code ? c.code : '$symbol ${c.code}';
  }

  /// 금액 칸 오른쪽의 통화(계좌의 통화). 여러 통화를 쓰면 눌러서 바꾸고, 그 통화에서 자주 쓰는 계좌가 골라진다.
  Widget _currencyButton(BuildContext context, LedgerSnapshot snap, Account? account) {
    final style = Theme.of(context).textTheme.titleSmall;
    final currencies = _currencies(snap, account);
    final current = foreignOf(snap) ?? account?.currency;
    if (currencies.length < 2 && kind == TransactionKind.transfer) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Center(widthFactor: 1, child: Text(current?.code ?? '', style: style)),
      );
    }
    return PopupMenuButton<String>(
      key: const Key('editor.currency'),
      tooltip: tr(context, '통화'),
      initialValue: current?.code,
      onSelected: (c) {
        final picked = CurrencyCode.tryParse(c);
        picked == null ? _pickOtherCurrency(snap) : _setCurrency(snap, picked);
      },
      itemBuilder: (_) => [
        for (final c in currencies) PopupMenuItem(value: c.code, child: Text(c.code)),
        if (kind != TransactionKind.transfer) PopupMenuItem(value: 'other', child: Text(tr(context, '다른 통화'))),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(current?.code ?? tr(context, '통화'), style: style),
          const Icon(Icons.arrow_drop_down),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 새 거래는 자주 쓰는 계좌를 고르려고 지난 거래가 올 때까지 잠깐 기다린다.
    // 고칠 때도 내용 자동완성에 쓰지만, 기다리지는 않는다.
    final past = ref.watch(allTransactionsProvider);
    if (widget.item == null && !loaded) {
      if (past.isLoading && !past.hasValue) return const Scaffold(body: Center(child: CircularProgressIndicator()));
      history = past.value ?? const [];
    }
    if (widget.embedded) {
      history = past.value ?? history;
      // 켜 둔 채 날이 바뀌면 오늘로(다른 날짜를 골라 두었으면 그대로).
      ref.listen(todayProvider, (before, now) {
        if (day == before) setState(() => day = now);
      });
    }
    return SnapshotBuilder(builder: (context, snap) {
        _load(snap);
        if (widget.embedded) _refreshChoices(snap);
        final message = validationMessage(context, snap);
        final account = snap.accountById[accountId];
        final counter = snap.accountById[counterAccountId];
        final options = categoryOptions(snap);
        final foreign = foreignOf(snap);
        // 환율이 나중에 도착하면 비어 있던 청구 예상 금액을 채운다.
        if (foreign != null && account != null && billedFromRate && billedController.text.isEmpty && (amount ?? Decimal.zero) > Decimal.zero &&
            snap.rateTable.rate(from: foreign, to: account.currency, on: day) != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() => _fillBilled(snap));
          });
        }
        return Scaffold(
          appBar: widget.embedded ? AppBar(titleSpacing: 16, title: SizedBox(width: double.infinity, child: _kindPicker(context, snap, account))) : AppBar(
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
          body: Column(children: [
            Expanded(child: _scrolled(CenteredListView(maxWidth: 640, bottom: 32, children: [
            if (widget.scan != null && !continued) 
              ReceiptSection(
                scan: widget.scan!,
                accountWarning: _receiptAccountWarning(context, snap),
                keepPhoto: _keepsReceipt,
                onKeepPhoto: _keepsReceipt || photos.length < PhotoTools.maxPhotos ? _setKeepReceipt : null,
              ),
            if (!widget.embedded) Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: _kindPicker(context, snap, account),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(children: [
                _dateField(context, snap),
                _accountField(snap, kind == TransactionKind.transfer ? tr(context, '출금 계좌') : _accountLabel(context), accountId, (v) {
                  accountId = v;
                  accountChosen = true;
                  // 카드는 골라 둔 통화를 이어 간다(달러를 고르고 원화 카드를 고르면 해외 결제). 다른 계좌는 그 계좌의 통화로.
                  if (snap.accountById[v]?.kind.isCard == false) currencyPick = null;
                  _accountOrKindChanged(snap);
                }),
                if (kind == TransactionKind.transfer)
                  _accountField(snap, tr(context, '입금 계좌'), counterAccountId, (v) => counterAccountId = v),
                _row(context, tr(context, '금액'), TextField(
                  key: const Key('editor.amount'),
                  controller: amountController,
                  focusNode: amountFocus,
                  style: _valueStyle(context),
                  autofocus: !widget.embedded && widget.item == null && amountController.text.isEmpty,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [AmountInputFormatter(AmountSeparators.of(context))],
                  decoration: _decoration(suffixIcon: _currencyButton(context, snap, account)),
                  onChanged: (_) => setState(() {
                    fillIncomingFromRate(snap);
                    _fillBilled(snap);
                  }),
                )),
                if (foreign != null && account != null) ..._foreignFields(context, snap, account, foreign),
                if (kind == TransactionKind.transfer) ...[
                  if (needsIncomingAmount(snap) && counter != null && account != null) ..._rateFields(context, snap, account, counter),
                  if (needsIncomingAmount(snap) && counter != null)
                    _row(context, tr(context, '입금액'), TextField(
                      key: const Key('editor.incoming'),
                      style: _valueStyle(context),
                      controller: incomingController,
                      focusNode: incomingFocus,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [AmountInputFormatter(AmountSeparators.of(context))],
                      decoration: _decoration(suffix: counter.currency.code),
                      onChanged: (_) => setState(() => incomingFromRate = false),
                    )),
                  if (needsIncomingAmount(snap) && counter != null && account != null) _rateSummary(context, snap, account, counter),
                  if (account != null) ..._feeFields(context, account, counter),
                ] else if (!widget.embedded)
                  _row(context, tr(context, '분류'), SearchPickerField(
                    key: const Key('editor.category'),
                    title: tr(context, '분류'),
                    value: categoryId,
                    style: _valueStyle(context),
                    decoration: _decoration(),
                    options: [
                      PickerOption(null, tr(context, '미분류')),
                      for (final c in options) PickerOption(c.id, c.name, parent: snap.categoryById[c.parentId]?.name),
                    ],
                    onChanged: (v) {
                      _closeKeyboard();
                      setState(() {
                        categoryId = v;
                        categoryChosen = true;
                      });
                    },
                  )),
                _row(context, tr(context, '내용'), SuggestField<ContentSuggestion>(
                  fieldKey: const Key('editor.content'),
                  controller: contentController,
                  optionsFor: (text) => suggestions(snap).matching(text),
                  labelOf: (s) => s.content,
                  detailOf: (s) => snap.categoryById[s.categoryId]?.name,
                  onChanged: (_) => setState(() => _matchCategory(snap)),
                  style: _valueStyle(context),
                  decoration: _decoration(),
                )),
                if (widget.embedded && kind != TransactionKind.transfer)
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: CategoryGrid(
                      snap: snap,
                      kind: kind,
                      value: categoryId,
                      onChanged: (v) {
                        HapticFeedback.selectionClick();
                        _closeKeyboard();
                        setState(() {
                          categoryId = v;
                          categoryChosen = true;
                        });
                      },
                      onManage: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const CategoriesPage())),
                    ),
                  ),
                if (widget.item == null && !widget.embedded)
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        key: const Key('editor.saveAndContinue'),
                        onPressed: message != null || saving ? null : () => _trySave(snap, keepOpen: true),
                        icon: const Icon(Icons.playlist_add_check),
                        label: Text(tr(context, '저장하고 계속 입력')),
                      ),
                    ),
                  ),
              ]),
            ),
            // 꼭 넣는 칸과 골라 넣는 칸을 나눈다.
            Container(height: 8, margin: const EdgeInsets.only(top: 20, bottom: 4), color: Theme.of(context).colorScheme.surfaceContainerHighest),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(children: [
                _row(context, tr(context, '메모'), TextField(
                  controller: memoController,
                  minLines: 1,
                  maxLines: 5,
                  style: _valueStyle(context),
                  decoration: _decoration(),
                )),
                _row(context, tr(context, '태그'), TextField(
                  controller: tagsController,
                  style: _valueStyle(context),
                  decoration: _decoration(hint: tr(context, '쉼표로 구분')),
                )),
              ]),
            ),
            if (kind == TransactionKind.expense) ...[
              SwitchListTile(
                key: const Key('editor.refundPending'),
                title: Text(tr(context, '환급 예정')),
                subtitle: Text(tr(context, '결제 취소처럼 나중에 돌려받을 돈이면 켜 두세요. 돌려받은 뒤 환급 예정 목록에서 지우면 잔액이 맞춰집니다.')),
                value: refundPending,
                onChanged: (v) => setState(() => refundPending = v),
              ),
            ],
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
            if (message != null && !widget.embedded)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Text(message, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.red)),
              ),
            ]))),
            // '입력' 탭은 바깥 화면이 키보드 높이를 이미 뺐으므로 높이로는 알 수 없다.
            if (numberFocuses.any((f) => f.hasFocus) && (widget.embedded || MediaQuery.viewInsetsOf(context).bottom > 0)) _currencyBar(context, snap, account),
            if (widget.embedded) _saveBar(context, snap, message),
          ]),
        );
      });
  }

  Widget _scrolled(Widget list) => widget.embedded ? PrimaryScrollController(controller: scroll, child: list) : list;

  /// '입력' 탭 아래에 늘 보이는 저장 단추와 영수증 단추. 빠진 것이 있으면 무엇인지 알려 준다.
  Widget _saveBar(BuildContext context, LedgerSnapshot snap, String? message) {
    final scheme = Theme.of(context).colorScheme;
    return TextFieldTapRegion(
      child: Material(
        color: scheme.surfaceContainer,
        child: SafeArea(
          top: false,
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                child: Row(children: [
                  Expanded(
                    child: FilledButton(
                      key: const Key('editor.save'),
                      onPressed: saving
                          ? null
                          : () {
                              if (message == null) {
                                _trySave(snap, keepOpen: true);
                                return;
                              }
                              showTopNotice(context, message);
                              if ((amount ?? Decimal.zero) <= Decimal.zero) amountFocus.requestFocus();
                            },
                      child: Text(tr(context, '저장')),
                    ),
                  ),
                  const SizedBox(width: 4),
                  ReceiptScanButton(background: scheme.surfaceContainer, onScanned: _openScan),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openScan(ReceiptScan scan, bool keepPhoto) async {
    final saved = await Navigator.push(
      context,
      MaterialPageRoute<bool>(builder: (_) => TransactionEditorPage(scan: scan, keepReceiptPhoto: keepPhoto), fullscreenDialog: true),
    );
    if (saved == true && mounted) showTopNotice(context, tr(context, '저장했습니다'));
  }

  /// '입력' 탭은 계속 떠 있다: 그사이 계좌나 분류가 지워지거나(숨기거나) 늦게 내려오면 다시 고른다.
  void _refreshChoices(LedgerSnapshot snap) {
    bool usable(String? id) => snap.accountById[id]?.isHidden == false;
    if (!usable(accountId)) {
      accountChosen = false;
      accountId = _frequent(snap, currencyPick) ?? _frequent(snap, null);
      _accountOrKindChanged(snap);
    }
    if (!usable(counterAccountId)) counterAccountId = null;
    if (categoryId != null && !snap.categoryById.containsKey(categoryId)) {
      categoryId = null;
      categoryChosen = false;
    }
  }

  /// 영수증 사진이 저장할 사진에 들어 있는지. 사진 구역에서 지워도 스위치가 함께 꺼진다.
  bool get _keepsReceipt => photos.any((p) => p.prepared != null && identical(p.prepared, widget.scan?.photo));

  void _setKeepReceipt(bool keep) {
    ReceiptPhotoChoice.save(keep);
    final scan = widget.scan!;
    setState(() => photos = [
          if (keep) EditorPhoto(prepared: scan.photo, isReceipt: true),
          for (final p in photos)
            if (!identical(p.prepared, scan.photo)) p,
        ]);
  }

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
  const ReceiptSection({super.key, required this.scan, required this.accountWarning, required this.keepPhoto, required this.onKeepPhoto});

  final ReceiptScan scan;
  final String? accountWarning;
  final bool keepPhoto;
  final ValueChanged<bool>? onKeepPhoto;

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
      if (scan.ocrAvailable) ...[
        SwitchListTile(
          key: const Key('receipt.keepPhoto'),
          title: Text(tr(context, '영수증 사진도 저장')),
          subtitle: Text(tr(context, '끄면 읽은 내용만 저장하고 사진은 남기지 않습니다.')),
          value: keepPhoto,
          onChanged: onKeepPhoto,
        ),
        ExpansionTile(
          title: Text(tr(context, '인식된 글자 (%lld줄)', [scan.lines.length]), style: small),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: SelectableText(scan.lines.join('\n'), style: small?.copyWith(fontFamily: 'monospace')),
            ),
          ],
        ),
      ],
    ]);
  }
}
