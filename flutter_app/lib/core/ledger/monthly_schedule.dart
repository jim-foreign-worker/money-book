import '../local_day.dart';

/// 고정 지출·수입의 '매월 n일' 일정.
class MonthlySchedule {
  MonthlySchedule({required int dayOfMonth, required this.start, this.end})
      : dayOfMonth = dayOfMonth.clamp(1, 31);

  /// 1~31. 그 달에 없는 날(31일, 2월 30일 등)은 그 달 마지막 날로 당긴다.
  int dayOfMonth;
  LocalDay start;
  LocalDay? end;

  /// 그 달의 기록일.
  LocalDay dayIn(YearMonth month) {
    final last = month.lastDay.day;
    return LocalDay.of(month.year, month.month, dayOfMonth < last ? dayOfMonth : last)!;
  }

  /// after(포함 안 함) 다음부터 through(포함)까지의 기록일. after가 없으면 시작일부터.
  List<LocalDay> occurrences({required LocalDay? after, required LocalDay through}) {
    final next = after?.addingDays(1) ?? start;
    final lower = start > next ? start : next;
    final limit = end ?? through;
    final upper = through < limit ? through : limit;
    if (!(lower <= upper)) return [];
    final result = <LocalDay>[];
    var month = lower.yearMonth;
    while (month.compareTo(upper.yearMonth) <= 0) {
      final day = dayIn(month);
      if (day >= lower && day <= upper) result.add(day);
      month = month.next;
    }
    return result;
  }

  /// on(포함) 이후 첫 기록일. 끝났으면 null.
  LocalDay? nextOccurrence({required LocalDay onOrAfter}) {
    final from = onOrAfter > start ? onOrAfter : start;
    var month = from.yearMonth;
    for (var i = 0; i < 2; i++) {
      final day = dayIn(month);
      if (day >= from) {
        final e = end;
        return (e == null || day <= e) ? day : null;
      }
      month = month.next;
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is MonthlySchedule && other.dayOfMonth == dayOfMonth && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(dayOfMonth, start, end);
}
