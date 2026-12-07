import '../local_day.dart';

/// 카드 결제일과 이용 기간 마감일. 마감일 다음에 처음 오는 결제일에 그 기간 대금을 낸다.
///
/// 예) 결제일 14일·마감 말일: 11/1~11/30 사용분을 12/14 에 낸다.
///     결제일 25일·마감 11일: 11/12~12/11 사용분을 12/25 에 낸다.
/// 날은 1~31 이고, 그달에 없는 날(31일, 2월 30일)은 그달 말일로 본다.
class CardBilling {
  const CardBilling({required this.payDay, required this.closeDay});

  final int payDay;
  final int closeDay;

  /// 마감한 달에 바로 내는가(마감일이 결제일보다 앞). 아니면 다음 달에 낸다.
  bool get paysInCloseMonth => closeDay < payDay;

  static LocalDay _clamped(YearMonth m, int day) => LocalDay.of(m.year, m.month, day) ?? m.lastDay;

  LocalDay payDateIn(YearMonth m) => _clamped(m, payDay);
  LocalDay closeDateIn(YearMonth m) => _clamped(m, closeDay);

  /// [payMonth] 에 내는 대금.
  CardStatement statementFor(YearMonth payMonth) {
    final closeMonth = paysInCloseMonth ? payMonth : payMonth.previous;
    final close = closeDateIn(closeMonth);
    final previousClose = closeDateIn(closeMonth.previous);
    return CardStatement(from: previousClose.addingDays(1), to: close, payDate: payDateIn(payMonth));
  }

  /// [day] 당일 또는 그 뒤에 오는 첫 결제의 대금.
  CardStatement nextStatement(LocalDay day) {
    final here = statementFor(day.yearMonth);
    return here.payDate >= day ? here : statementFor(day.yearMonth.next);
  }

  /// [after] 뒤부터 [through] 까지(양 끝 중 through 포함) 결제일이 온 대금들, 오래된 것부터.
  Iterable<CardStatement> statementsDue({required LocalDay after, required LocalDay through}) sync* {
    for (var m = after.yearMonth; m.compareTo(through.yearMonth) <= 0; m = m.next) {
      final s = statementFor(m);
      if (s.payDate > after && s.payDate <= through) yield s;
    }
  }
}

/// 한 번의 카드 대금: 이용 기간(양 끝 포함)과 결제일.
class CardStatement {
  const CardStatement({required this.from, required this.to, required this.payDate});

  final LocalDay from;
  final LocalDay to;
  final LocalDay payDate;

  bool covers(LocalDay day) => day >= from && day <= to;

  @override
  bool operator ==(Object other) => other is CardStatement && other.from == from && other.to == to && other.payDate == payDate;

  @override
  int get hashCode => Object.hash(from, to, payDate);

  @override
  String toString() => '$from~$to → $payDate';
}
