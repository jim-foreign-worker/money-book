/// 시간대와 무관한 '날짜' 값. 거래일과 환율 고시일. Swift `LocalDay` 이식.
///
/// 거래일은 입력한 기기의 시간대 기준 날짜로 고정해 저장한다(day_number = 1970-01-01부터 일수).
/// 나중에 다른 시간대에서 열어도 거래일(=적용 환율 날짜)이 바뀌지 않게 하기 위해서다.
class LocalDay implements Comparable<LocalDay> {
  const LocalDay._(this.year, this.month, this.day);

  final int year;
  final int month;
  final int day;

  /// 없는 날짜(2023-02-29, 13월 등)면 null.
  static LocalDay? of(int year, int month, int day) {
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    final d = DateTime.utc(year, month, day);
    if (d.year != year || d.month != month || d.day != day) return null;
    return LocalDay._(year, month, day);
  }

  /// 주어진 시각을 기기 시간대(또는 그 시각이 가진 시간대)의 날짜로 바꾼다.
  factory LocalDay.fromDateTime(DateTime dateTime) => LocalDay._(dateTime.year, dateTime.month, dateTime.day);

  factory LocalDay.today() => LocalDay.fromDateTime(DateTime.now());

  /// 1970-01-01부터 지난 일수.
  factory LocalDay.fromDayNumber(int dayNumber) {
    final d = DateTime.fromMillisecondsSinceEpoch(dayNumber * 86400000, isUtc: true);
    return LocalDay._(d.year, d.month, d.day);
  }

  /// "yyyy-MM-dd" 형식.
  static LocalDay? tryParseIso(String iso) {
    final parts = iso.split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]), m = int.tryParse(parts[1]), d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    return of(y, m, d);
  }

  String get iso =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';

  int get dayNumber => DateTime.utc(year, month, day).millisecondsSinceEpoch ~/ 86400000;

  LocalDay addingDays(int days) => LocalDay.fromDayNumber(dayNumber + days);

  /// 그날 0시(기기 시간대).
  DateTime get startDate => DateTime(year, month, day);

  /// 1 = 월요일 … 7 = 일요일 (DateTime.weekday 와 같다).
  int get weekday => DateTime.utc(year, month, day).weekday;

  YearMonth get yearMonth => YearMonth(year, month);

  @override
  int compareTo(LocalDay other) => dayNumber.compareTo(other.dayNumber);

  bool operator <(LocalDay other) => compareTo(other) < 0;
  bool operator <=(LocalDay other) => compareTo(other) <= 0;
  bool operator >(LocalDay other) => compareTo(other) > 0;
  bool operator >=(LocalDay other) => compareTo(other) >= 0;

  @override
  bool operator ==(Object other) =>
      other is LocalDay && other.year == year && other.month == month && other.day == day;

  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  String toString() => iso;
}

/// 통계의 월 단위.
class YearMonth implements Comparable<YearMonth> {
  const YearMonth(this.year, this.month);

  final int year;
  final int month;

  LocalDay get firstDay => LocalDay.of(year, month, 1)!;
  LocalDay get lastDay => next.firstDay.addingDays(-1);
  YearMonth get next => month == 12 ? YearMonth(year + 1, 1) : YearMonth(year, month + 1);
  YearMonth get previous => month == 1 ? YearMonth(year - 1, 12) : YearMonth(year, month - 1);

  /// 그달의 모든 날.
  Iterable<LocalDay> get days sync* {
    for (var n = firstDay.dayNumber; n <= lastDay.dayNumber; n++) {
      yield LocalDay.fromDayNumber(n);
    }
  }

  bool contains(LocalDay day) => day.year == year && day.month == month;

  /// 예산 키(yyyymm).
  int get key => year * 100 + month;

  @override
  int compareTo(YearMonth other) => key.compareTo(other.key);

  @override
  bool operator ==(Object other) => other is YearMonth && other.year == year && other.month == month;

  @override
  int get hashCode => Object.hash(year, month);

  @override
  String toString() => '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';
}

/// 양 끝을 포함하는 날짜 구간. Swift `ClosedRange<LocalDay>` 대응.
class DayRange {
  const DayRange(this.lowerBound, this.upperBound);

  final LocalDay lowerBound;
  final LocalDay upperBound;

  /// 한 달 전체.
  factory DayRange.month(YearMonth month) => DayRange(month.firstDay, month.lastDay);

  bool contains(LocalDay day) => lowerBound <= day && day <= upperBound;

  @override
  bool operator ==(Object other) =>
      other is DayRange && other.lowerBound == lowerBound && other.upperBound == upperBound;

  @override
  int get hashCode => Object.hash(lowerBound, upperBound);

  @override
  String toString() => '$lowerBound...$upperBound';
}
