import 'package:decimal/decimal.dart';

import 'currency_code.dart';
import 'local_day.dart';

/// 거래 구분. Swift `TransactionKind` 이식. DB·서버에는 [name] 문자열로 저장한다.
enum TransactionKind {
  income,
  expense,
  transfer;

  /// 화면·엑셀에 쓰는 한국어 이름(엑셀 머리글·셀과 같은 값).
  String get title => switch (this) {
        TransactionKind.income => '수입',
        TransactionKind.expense => '지출',
        TransactionKind.transfer => '이체',
      };

  static TransactionKind? fromName(String? name) {
    for (final k in values) {
      if (k.name == name) return k;
    }
    return null;
  }

  /// 엑셀의 '구분' 셀을 해석한다.
  static TransactionKind? fromCell(String cell) {
    switch (cell.trim().toLowerCase()) {
      case '수입' || '입금' || 'income' || 'in':
        return TransactionKind.income;
      case '지출' || '출금' || '소비' || 'expense' || 'out':
        return TransactionKind.expense;
      case '이체' || '계좌이체' || '이체지출' || '이체출금' || 'transfer':
        return TransactionKind.transfer;
    }
    return null;
  }
}

/// 저장소와 무관한 거래 값. 통계·내보내기 계산에 쓴다.
///
/// 금액은 출금 계좌의 통화로 저장한다. 환산 금액은 저장하지 않고 그때그때 계산한다
/// (나중에 환율을 고치거나 기준 통화를 바꿔도 통계가 맞게 하려고).
class TransactionRecord {
  const TransactionRecord({
    required this.id,
    required this.day,
    required this.kind,
    required this.amount,
    required this.currency,
    required this.accountId,
    this.counterAccountId,
    this.incomingAmount,
    this.categoryName,
    this.subcategoryName,
    this.content = '',
  });

  final String id;
  final LocalDay day;
  final TransactionKind kind;

  /// 항상 양수.
  final Decimal amount;
  final CurrencyCode currency;
  final String accountId;

  /// 이체의 입금 계좌.
  final String? counterAccountId;

  /// 통화가 다른 계좌로 이체할 때 실제로 들어온 금액(입금 계좌 통화).
  final Decimal? incomingAmount;
  final String? categoryName;
  final String? subcategoryName;
  final String content;
}

class AccountRecord {
  AccountRecord({required this.id, required this.name, required this.currency, Decimal? openingBalance})
      : openingBalance = openingBalance ?? Decimal.zero;

  final String id;
  final String name;
  final CurrencyCode currency;
  final Decimal openingBalance;
}
