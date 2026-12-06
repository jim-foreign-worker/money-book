import 'package:decimal/decimal.dart';
import 'package:intl/intl.dart';

import 'currency_code.dart';

/// 통화가 붙은 금액. Swift `Money` 이식.
class Money {
  const Money(this.amount, this.currency);

  final Decimal amount;
  final CurrencyCode currency;

  /// 표시 자리수로 반올림한 값(KRW 0자리, USD 2자리). 반올림은 표시·최종 결과에서만 한다.
  Decimal get roundedForDisplay => amount.round(scale: currency.minorUnits);

  /// 표시용 문자열. 예: ₩12,000 / $1.50 / 12.000 ₫
  String format([String? locale]) {
    final f = NumberFormat.simpleCurrency(locale: locale, name: currency.code, decimalDigits: currency.minorUnits);
    // NumberFormat 은 double 만 받는다. 표시 자리수로 먼저 반올림해 오차가 화면에 나오지 않게 한다.
    return f.format(roundedForDisplay.toDouble());
  }

  @override
  bool operator ==(Object other) => other is Money && other.amount == amount && other.currency == currency;

  @override
  int get hashCode => Object.hash(amount, currency);

  @override
  String toString() => '$amount $currency';
}
