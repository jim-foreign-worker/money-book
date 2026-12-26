import 'package:shared_preferences/shared_preferences.dart';

import '../core/local_day.dart';
import '../core/messages/card_message_parser.dart';
import '../core/money.dart';
import '../core/records.dart';
import 'models.dart';
import 'repository.dart';

/// 카드·은행 문자로 거래를 넣을 때 쓰는 공통 규칙: 계좌 후보, 중복 판정, 승인 취소의 원래 거래 찾기.
/// 붙여넣기·모아서 붙여넣기·(나중에) 알림 자동 입력이 모두 같은 규칙을 쓴다. Swift MessageMatching 이식.
class MessageMatching {
  MessageMatching._(this._prefs);

  static Future<MessageMatching> load() async => MessageMatching._(await SharedPreferences.getInstance());

  final SharedPreferences _prefs;

  /// 승인 취소가 원래 승인을 찾아보는 기간(취소일 포함 이전 n일).
  static const cancellationLookbackDays = 60;
  static const _cancellationsKey = 'processedCancellations';

  static List<MessageAccountCandidate> candidates(List<Account> accounts) => accounts
      .where((a) => !a.isHidden)
      .map((a) => MessageAccountCandidate(id: a.id, name: a.name, currency: a.currency, isCard: a.kind.isCard))
      .toList();

  /// 문자에서 만들 거래 구분. 승인 취소는 원래 승인을 못 찾았을 때만 수입으로 넣는다.
  static TransactionKind kindOf(MessageDraft draft) =>
      draft.kind == MessageDraftKind.expense ? TransactionKind.expense : TransactionKind.income;

  static String normalize(String text) => text.replaceAll(RegExp(r'\s'), '').toLowerCase();

  Set<String> get _processedCancellations => (_prefs.getStringList(_cancellationsKey) ?? const []).toSet();

  /// 이미 기록한 문자인지: 원문이 같거나, 같은 날·금액·계좌·구분의 거래가 있으면 중복.
  /// (구분을 함께 봐서 같은 날 같은 금액의 승인과 승인 취소를 중복으로 보지 않는다.)
  bool isDuplicate(MessageDraft draft, LocalDay day, String? accountId, List<Txn> items) {
    final original = normalize(draft.original);
    if (draft.kind == MessageDraftKind.cancel && original.isNotEmpty && _processedCancellations.contains(original)) return true;
    final kind = kindOf(draft);
    return items.any((item) {
      if (original.isNotEmpty && normalize(item.sourceMessage) == original) return true;
      if (original.isNotEmpty && normalize(item.pendingCancelMessage) == original) return true;
      if (_isForeign(item, draft)) return item.day == day && item.kind == kind && _sameMerchant(item, draft);
      if (accountId == null) return false;
      return item.day == day && item.amount == draft.amount && item.kind == kind && item.accountId == accountId;
    });
  }

  /// 문자의 외화 금액으로 결제한 해외 결제 거래인가. 거래의 금액·계좌는 카드 통화라서 문자의 금액·계좌와 견줄 수 없다.
  static bool _isForeign(Txn t, MessageDraft draft) => t.original == Money(draft.amount, draft.currency);

  static bool _sameMerchant(Txn t, MessageDraft draft) {
    final merchant = normalize(draft.merchant ?? '');
    return merchant.isNotEmpty && normalize(t.content).contains(merchant);
  }

  /// 승인 취소에 맞는 원래 승인 거래: 같은 금액·통화의 지출, 취소일 이전 60일 안.
  /// 계좌를 알면 같은 계좌, 모르면 가맹점 이름이 같아야 한다(엉뚱한 거래를 지우지 않게).
  /// 해외 결제는 결제한 외화 금액으로 견주고, 계좌를 알아도 가맹점 이름이 같아야 한다(문자의 통화로 찾은 계좌는 그 카드가 아니다).
  /// 가맹점 이름이 같은 것 → 최근 것 순으로 고른다.
  static Txn? approval(MessageDraft draft, LocalDay day, String? accountId, List<Txn> items,
      {required Map<String, Account> accounts, Set<String> excluding = const {}}) {
    if (draft.kind != MessageDraftKind.cancel) return null;
    final low = day.dayNumber - cancellationLookbackDays;
    bool sameMerchant(Txn t) => _sameMerchant(t, draft);
    final matches = items.where((t) =>
        t.kind == TransactionKind.expense &&
        t.day.dayNumber <= day.dayNumber &&
        t.day.dayNumber >= low &&
        !excluding.contains(t.id) &&
        t.pendingCancelMessage.isEmpty &&
        (_isForeign(t, draft)
            ? sameMerchant(t)
            : t.amount == draft.amount &&
                accounts[t.accountId]?.currency == draft.currency &&
                (accountId != null ? t.accountId == accountId : sameMerchant(t))));
    Txn? best;
    for (final t in matches) {
      if (best == null) {
        best = t;
        continue;
      }
      if (sameMerchant(t) != sameMerchant(best)) {
        if (sameMerchant(t)) best = t;
        continue;
      }
      final c = t.day.dayNumber.compareTo(best.day.dayNumber);
      if (c > 0 || (c == 0 && t.createdAt.compareTo(best.createdAt) > 0)) best = t;
    }
    return best;
  }

  /// 같이 붙여 넣은 문자 중 승인 취소에 맞는 승인(같은 규칙: 금액·통화·날짜, 계좌 또는 가맹점).
  static bool isApproval(MessageDraft approval, String? approvalAccountId, MessageDraft cancel, String? cancelAccountId, LocalDay today) {
    if (approval.kind != MessageDraftKind.expense || cancel.kind != MessageDraftKind.cancel) return false;
    if (approval.amount != cancel.amount || approval.currency != cancel.currency) return false;
    if ((approval.day ?? today) > (cancel.day ?? today)) return false;
    if (cancelAccountId != null) return approvalAccountId == cancelAccountId;
    final merchant = cancel.merchant == null ? '' : normalize(cancel.merchant!);
    return merchant.isNotEmpty && normalize(approval.merchant ?? '').contains(merchant);
  }

  /// 승인 취소로 원래 거래를 지웠다는 기록. 같은 취소 문자가 다시 와도 수입으로 넣지 않게 한다.
  /// (이 기기의 붙여넣기만 대상이라 동기화하지 않는다. 최근 200건만 남긴다.)
  Future<void> rememberCancellation(String text) async {
    final original = normalize(text);
    if (original.isEmpty) return;
    final list = (_prefs.getStringList(_cancellationsKey) ?? []).where((e) => e != original).toList()..add(original);
    await _prefs.setStringList(_cancellationsKey, list.length > 200 ? list.sublist(list.length - 200) : list);
  }

  /// 확인 대기 중인 승인 취소를 받아들여 원래 거래를 지운다.
  Future<void> confirmPendingCancellation(LedgerRepository repo, Txn item) async {
    await rememberCancellation(item.pendingCancelMessage);
    await repo.deleteTransactions([item.id]);
  }

  /// 확인 대기 중인 승인 취소를 무시한다(거래는 그대로, 같은 문자가 다시 와도 다시 묻지 않는다).
  Future<void> dismissPendingCancellation(LedgerRepository repo, Txn item) async {
    await rememberCancellation(item.pendingCancelMessage);
    await repo.setPendingCancel(item.id, '');
  }

  /// "12월 5일 · 김밥천국 ₩8,500" 의 재료(날짜는 화면에서 형식화).
  static String describe(Txn item, {required String fallbackName, required Account? account, String? locale}) {
    final name = item.content.isEmpty ? fallbackName : item.content;
    final money = account == null ? item.amount.toString() : Money(item.amount, account.currency).format(locale);
    return '$name $money';
  }
}
