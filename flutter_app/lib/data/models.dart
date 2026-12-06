import 'package:decimal/decimal.dart';
import 'package:powersync/sqlite3_common.dart' show Row;

import '../core/currency_code.dart';
import '../core/decimal_text.dart';
import '../core/local_day.dart';
import '../core/records.dart';

// 화면에서 쓰는 값 객체. DB 행(Row)에서 읽는다. 쓰기는 LedgerRepository 가 SQL 로 한다.

Decimal _dec(Object? v) => DecimalText.decode(v as String?) ?? Decimal.zero;
Decimal? _decOrNull(Object? v) => DecimalText.decode(v as String?);
String _str(Object? v) => (v as String?) ?? '';
bool _bool(Object? v) => (v as int? ?? 0) != 0;
CurrencyCode _cur(Object? v) => CurrencyCode.tryParse(_str(v)) ?? CurrencyCode.krw;

/// 계좌 종류. 대출·신용카드는 부채라서 잔액이 보통 마이너스다.
enum AccountKind {
  cash, bank, checkCard, creditCard, savings, investment, insurance, loan, realEstate, other;

  static AccountKind fromName(String? name) =>
      values.firstWhere((k) => k.name == name, orElse: () => AccountKind.bank);

  bool get isLiability => this == loan || this == creditCard;
  bool get isCard => this == creditCard || this == checkCard;
}

class Household {
  Household(Row r)
      : id = r['id'] as String,
        name = _str(r['name']),
        baseCurrency = _cur(r['base_currency']);
  final String id;
  final String name;
  final CurrencyCode baseCurrency;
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
        isHidden = _bool(r['is_hidden']),
        sortOrder = r['sort_order'] as int? ?? 0;
  final String id;
  final String? groupId;
  final String name;
  final AccountKind kind;
  final CurrencyCode currency;
  final Decimal openingBalance;
  final bool isPrivate;
  final bool isHidden;
  final int sortOrder;

  AccountRecord get record => AccountRecord(id: id, name: name, currency: currency, openingBalance: openingBalance);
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
