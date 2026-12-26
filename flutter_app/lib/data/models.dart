import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:powersync/sqlite3_common.dart' show Row;

import '../core/currency_code.dart';
import '../core/decimal_text.dart';
import '../core/ledger/card_billing.dart';
import '../core/local_day.dart';
import '../core/money.dart';
import '../core/records.dart';

// 화면에서 쓰는 값 객체. DB 행(Row)에서 읽는다. 쓰기는 LedgerRepository 가 SQL 로 한다.

Decimal _dec(Object? v) => DecimalText.decode(v as String?) ?? Decimal.zero;
Decimal? _decOrNull(Object? v) => DecimalText.decode(v as String?);
String _str(Object? v) => (v as String?) ?? '';
bool _bool(Object? v) => (v as int? ?? 0) != 0;
CurrencyCode _cur(Object? v) => CurrencyCode.tryParse(_str(v)) ?? CurrencyCode.krw;

/// 계좌 종류. 대출·신용카드는 부채라서 잔액이 보통 마이너스다.
/// 계좌 종류 = 자산 화면의 기본 그룹. 순서가 화면 순서다. DB 에는 name 을 저장한다.
/// 사용자가 만든 그룹(account_groups)에 넣은 계좌도 종류는 그대로 가진다(아이콘·자산/부채 계산).
enum AccountKind {
  cash, bank, creditCard, checkCard, prepaidCard, savings, investment, overdraft, loan, insurance, other;

  /// 모르는 값은 은행으로. 예전 'realEstate'(부동산)는 기본 그룹에서 빠져 기타로 읽는다.
  static AccountKind fromName(String? name) {
    if (name == 'realEstate') return AccountKind.other;
    return values.firstWhere((k) => k.name == name, orElse: () => AccountKind.bank);
  }

  bool get isLiability => this == creditCard || this == overdraft || this == loan;
  bool get isCard => this == creditCard || this == checkCard || this == prepaidCard;
}

/// 해외 결제의 외화 금액. 이체이거나 값이 온전하지 않으면 null.
Money? _original(Row r) {
  final amount = _decOrNull(r['original_amount']), currency = CurrencyCode.tryParse(_str(r['original_currency']));
  return amount == null || currency == null || r['kind'] == 'transfer' ? null : Money(amount, currency);
}

class Household {
  Household(Row r)
      : id = r['id'] as String,
        name = _str(r['name']),
        baseCurrency = _cur(r['base_currency']),
        ownerId = _str(r['owner_id']);
  final String id;
  final String name;
  final CurrencyCode baseCurrency;
  final String ownerId;
}

class AccountGroup {
  AccountGroup(Row r)
      : id = r['id'] as String,
        name = _str(r['name']),
        sortOrder = r['sort_order'] as int? ?? 0;
  final String id;
  final String name;
  final int sortOrder;
}

class Account {
  Account(Row r)
      : id = r['id'] as String,
        groupId = r['group_id'] as String?,
        name = _str(r['name']),
        kind = AccountKind.fromName(r['kind'] as String?),
        currency = _cur(r['currency']),
        openingBalance = _dec(r['opening_balance']),
        isPrivate = r['visibility'] == 'private',
        ownerId = _str(r['owner_id']),
        isHidden = _bool(r['is_hidden']),
        sortOrder = r['sort_order'] as int? ?? 0,
        paymentAccountId = r['payment_account_id'] as String?,
        payDay = r['pay_day'] as int?,
        closeDay = r['close_day'] as int?,
        autoPayAfter = r['auto_pay_after'] as int?,
        createdAt = _str(r['created_at']);
  final String id;
  final String? groupId;
  final String name;
  final AccountKind kind;
  final CurrencyCode currency;
  final Decimal openingBalance;
  final bool isPrivate;
  final String ownerId;
  final bool isHidden;
  final int sortOrder;

  /// 카드 대금이 빠져나가는 계좌(카드만). 선결제 때 이 계좌 → 카드 이체를 만든다.
  final String? paymentAccountId;

  /// 카드 결제일·이용 기간 마감일(1~31, 카드만). 둘 다 있어야 결제 예정액을 계산한다.
  final int? payDay;
  final int? closeDay;

  /// 결제일 자동 기록: 이 날(day number) 뒤의 결제일부터 기록한다. null = 꺼짐.
  final int? autoPayAfter;
  final String createdAt;

  CardBilling? get billing => payDay == null || closeDay == null ? null : CardBilling(payDay: payDay!, closeDay: closeDay!);

  AccountRecord get record => AccountRecord(id: id, name: name, currency: currency, openingBalance: openingBalance);

  /// 이 계좌에 기록을 쓸 수 있나(서버 can_edit_account 와 같은 규칙: 공동 계좌이거나 내 계좌).
  /// 부모가 보는 자녀의 개인 계좌는 보기만 한다.
  bool canEdit(String userId) => !isPrivate || ownerId.isEmpty || ownerId == userId;
}

/// 분류. parentId 가 없으면 대분류, 있으면 소분류.
class Category {
  Category(Row r)
      : id = r['id'] as String,
        parentId = r['parent_id'] as String?,
        name = _str(r['name']),
        kind = TransactionKind.fromName(r['kind'] as String?) ?? TransactionKind.expense,
        sortOrder = r['sort_order'] as int? ?? 0;
  final String id;
  final String? parentId;
  final String name;
  final TransactionKind kind;
  final int sortOrder;
  bool get isTopLevel => parentId == null;
}

/// 거래. 금액은 출금 계좌 통화로 저장하고 환산 금액은 저장하지 않는다.
class Txn {
  Txn(Row r)
      : id = r['id'] as String,
        accountId = _str(r['account_id']),
        counterAccountId = r['counter_account_id'] as String?,
        categoryId = r['category_id'] as String?,
        importBatchId = r['import_batch_id'] as String?,
        day = LocalDay.fromDayNumber(r['day_number'] as int? ?? 0),
        kind = TransactionKind.fromName(r['kind'] as String?) ?? TransactionKind.expense,
        amount = _dec(r['amount']),
        incomingAmount = _decOrNull(r['incoming_amount']),
        content = _str(r['content']),
        memo = _str(r['memo']),
        tags = _str(r['tags']).split(',').map((t) => t.trim()).where((t) => t.isNotEmpty).toList(),
        recurringKey = r['recurring_key'] as String?,
        sourceMessage = _str(r['source_message']),
        pendingCancelMessage = _str(r['pending_cancel_message']),
        settledBy = r['settled_by'] as String?,
        quotedRate = _decOrNull(r['quoted_rate']),
        quotedRateUnit = r['quoted_rate_unit'] == null ? null : CurrencyCode.tryParse(r['quoted_rate_unit'] as String),
        feeFor = r['fee_for'] as String?,
        refundPending = r['kind'] == 'expense' && _bool(r['refund_pending']),
        original = _original(r),
        billingPending = _original(r) != null && _bool(r['billing_pending']),
        createdBy = _str(r['created_by']),
        createdAt = _str(r['created_at']),
        attachmentCount = r['attachment_count'] as int? ?? 0;
  final String id;
  final String accountId;
  final String? counterAccountId;
  final String? categoryId;
  final String? importBatchId;
  final LocalDay day;
  final TransactionKind kind;
  final Decimal amount;
  final Decimal? incomingAmount;
  final String content;
  final String memo;
  final List<String> tags;
  final String? recurringKey;
  final String sourceMessage;
  final String pendingCancelMessage;

  /// 카드 사용 내역을 미리 갚은 이체 거래 id. 그 이체를 지우면 비워진다.
  final String? settledBy;

  /// 은행 고시 환율(기록용): 1 [quotedRateUnit] = [quotedRate] (상대 통화). 잔액은 amount·incomingAmount 로만 정해진다.
  final Decimal? quotedRate;
  final CurrencyCode? quotedRateUnit;

  /// 이 거래가 수수료 지출이면 딸린 이체 id. 그 이체를 지우면 함께 지워진다.
  final String? feeFor;

  /// 돈은 나갔지만 나중에 돌려받을 지출(환급 예정). 돌려받으면 지우고, 못 받으면 표시만 푼다. 지출에서만 참.
  final bool refundPending;

  /// 해외 결제: 실제로 결제한 외화 금액(기록용). 잔액·통계는 [amount](계좌 통화)로만 계산한다. 이체에는 없다.
  final Money? original;

  /// [amount] 가 아직 환율로 계산한 예상 금액인가(카드사 청구 전). 해외 결제에서만 참.
  final bool billingPending;

  /// 입력한 사람(로그인 전이면 'local').
  final String createdBy;
  final String createdAt;

  /// 목록 쿼리에서만 채운다.
  final int attachmentCount;

  /// 통계용 값. 계좌·분류 이름은 [LedgerSnapshot] 이 채운다.
  TransactionRecord record({required CurrencyCode currency, String? categoryName, String? subcategoryName}) =>
      TransactionRecord(
        id: id, day: day, kind: kind, amount: amount, currency: currency, accountId: accountId,
        counterAccountId: counterAccountId, incomingAmount: incomingAmount,
        categoryName: categoryName, subcategoryName: subcategoryName, content: content,
      );
}

class Attachment {
  Attachment(Row r)
      : id = r['id'] as String,
        transactionId = _str(r['transaction_id']),
        imagePath = r['image_path'] as String?,
        thumbPath = r['local_thumb'] as String?,
        isReceipt = _bool(r['is_receipt']),
        sortOrder = r['sort_order'] as int? ?? 0;
  final String id;
  final String transactionId;
  final String? imagePath;
  final String? thumbPath;
  final bool isReceipt;
  final int sortOrder;
}

/// 월 예산(기준 통화). categoryId 가 없으면 전체 예산. yearMonthKey 0 = 매월, yyyymm = 그달만.
class Budget {
  Budget(Row r)
      : id = r['id'] as String,
        categoryId = r['category_id'] as String?,
        yearMonthKey = r['year_month_key'] as int? ?? 0,
        amount = _dec(r['amount']);
  final String id;
  final String? categoryId;
  final int yearMonthKey;
  final Decimal amount;

  static const everyMonthKey = 0;
}

extension BudgetList on List<Budget> {
  /// 그달 예산. 분류를 주면 그 분류 예산(그달 값 → 매월 값), null 이면 전체 = 분류별 예산의 합.
  /// 없거나 0이면 null(예산 기능 꺼짐).
  Decimal? amountFor(YearMonth month, {String? categoryId}) {
    if (categoryId == null) {
      final ids = map((b) => b.categoryId).whereType<String>().toSet();
      final total = ids.fold(Decimal.zero, (sum, id) => sum + (_categoryAmount(month, id) ?? Decimal.zero));
      return total > Decimal.zero ? total : null;
    }
    return _categoryAmount(month, categoryId);
  }

  Decimal? _categoryAmount(YearMonth month, String id) {
    final matching = where((b) => b.categoryId == id);
    Budget? pick;
    for (final b in matching) {
      if (b.yearMonthKey == month.key) pick = b;
    }
    pick ??= matching.where((b) => b.yearMonthKey == Budget.everyMonthKey).firstOrNull;
    final value = pick?.amount;
    if (value == null || value <= Decimal.zero) return null;
    return value;
  }
}

/// 고정 지출·수입(매월 n일).
class RecurringRule {
  RecurringRule(Row r)
      : id = r['id'] as String,
        accountId = r['account_id'] as String?,
        categoryId = r['category_id'] as String?,
        content = _str(r['content']),
        kind = TransactionKind.fromName(r['kind'] as String?) ?? TransactionKind.expense,
        amount = _dec(r['amount']),
        dayOfMonth = r['day_of_month'] as int? ?? 1,
        startDayNumber = r['start_day_number'] as int? ?? 0,
        endDayNumber = r['end_day_number'] as int?,
        lastGeneratedDayNumber = r['last_generated_day_number'] as int? ?? 0,
        isActive = _bool(r['is_active']),
        memo = _str(r['memo']);
  final String id;
  final String? accountId;
  final String? categoryId;
  final String content;
  final TransactionKind kind;
  final Decimal amount;
  final int dayOfMonth;
  final int startDayNumber;
  final int? endDayNumber;
  final int lastGeneratedDayNumber;
  final bool isActive;
  final String memo;

  LocalDay? get lastGenerated => lastGeneratedDayNumber == 0 ? null : LocalDay.fromDayNumber(lastGeneratedDayNumber);
  String keyFor(LocalDay day) => '$id:${day.dayNumber}';
}

class ImportBatch {
  ImportBatch(Row r)
      : id = r['id'] as String,
        fileName = _str(r['file_name']),
        rowCount = r['row_count'] as int? ?? 0,
        createdAt = _str(r['created_at']),
        remaining = r['remaining'] as int? ?? 0;
  final String id;
  final String fileName;
  final int rowCount;
  final String createdAt;

  /// 아직 남아 있는 거래 수(목록 쿼리에서 채움).
  final int remaining;
}

/// 되돌릴 수 있는 가계부 초기화 하나.
class ResetBackup {
  ResetBackup(Row r)
      : id = r['id'] as String,
        transactionCount = r['transaction_count'] as int? ?? 0,
        createdAt = DateTime.tryParse(_str(r['created_at'])) ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  final String id;
  final int transactionCount;
  final DateTime createdAt;

  /// 이 기간이 지나면 되돌릴 수 없다.
  static const keep = Duration(days: 30);
  DateTime get until => createdAt.add(keep);
}

/// 서버가 받지 않은 변경 하나(이 기기에만 남는다). 화면의 값은 서버 값으로 돌아갔다.
class RejectedUpload {
  RejectedUpload(Row r)
      : id = r['id'] as String,
        table = _str(r['table_name']),
        rowId = _str(r['row_id']),
        op = _str(r['op']),
        data = _json(r['data']),
        code = _str(r['code']),
        message = _str(r['message']),
        createdAt = _str(r['created_at']);
  final String id;
  final String table;
  final String rowId;

  /// put(추가), patch(수정), delete(삭제).
  final String op;

  /// 올리려던 값. 삭제는 비어 있다.
  final Map<String, Object?> data;
  final String code;
  final String message;
  final String createdAt;

  static Map<String, Object?> _json(Object? v) {
    if (v is! String || v.isEmpty) return const {};
    try {
      final decoded = jsonDecode(v);
      return decoded is Map<String, Object?> ? decoded : const {};
    } on FormatException {
      return const {};
    }
  }
}

/// 환율 한 줄(수동 또는 API).
class RateRow {
  RateRow(Row r, {required this.isManual})
      : id = r['id'] as String,
        day = LocalDay.fromDayNumber(r['day_number'] as int? ?? 0),
        base = _cur(r['base']),
        quote = _cur(r['quote']),
        rate = _dec(r['rate']),
        source = _str(r['source']);
  final String id;
  final LocalDay day;
  final CurrencyCode base;
  final CurrencyCode quote;
  final Decimal rate;
  final String source;
  final bool isManual;
}
