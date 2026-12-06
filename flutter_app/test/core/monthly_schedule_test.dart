// Swift MonthlyScheduleTests.swift 를 옮긴 것.
import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/core/ledger/monthly_schedule.dart';
import 'package:money_book/core/local_day.dart';

LocalDay d(String iso) => LocalDay.tryParseIso(iso)!;

void main() {
  test('monthlyFromStart', () {
    final s = MonthlySchedule(dayOfMonth: 25, start: d('2026-09-10'));
    expect(s.occurrences(after: null, through: d('2026-12-06')).map((x) => x.iso),
        ['2026-09-25', '2026-10-25', '2026-11-25']);
  });

  test('continuesAfterLastGenerated', () {
    final s = MonthlySchedule(dayOfMonth: 25, start: d('2026-09-10'));
    expect(s.occurrences(after: d('2026-10-25'), through: d('2026-12-25')).map((x) => x.iso),
        ['2026-11-25', '2026-12-25']);
    expect(s.occurrences(after: d('2026-11-25'), through: d('2026-12-06')), isEmpty);
  });

  test('clampsToMonthEnd', () {
    final s = MonthlySchedule(dayOfMonth: 31, start: d('2026-01-01'));
    expect(s.occurrences(after: null, through: d('2026-04-30')).map((x) => x.iso),
        ['2026-01-31', '2026-02-28', '2026-03-31', '2026-04-30']);
    expect(MonthlySchedule(dayOfMonth: 30, start: d('2028-02-01')).dayIn(const YearMonth(2028, 2)).iso, '2028-02-29');
  });

  test('respectsEnd', () {
    final s = MonthlySchedule(dayOfMonth: 5, start: d('2026-01-01'), end: d('2026-03-04'));
    expect(s.occurrences(after: null, through: d('2026-12-31')).map((x) => x.iso), ['2026-01-05', '2026-02-05']);
    expect(s.nextOccurrence(onOrAfter: d('2026-02-06')), isNull);
  });

  test('nextOccurrence', () {
    final s = MonthlySchedule(dayOfMonth: 15, start: d('2026-01-01'));
    expect(s.nextOccurrence(onOrAfter: d('2026-12-06'))?.iso, '2026-12-15');
    expect(s.nextOccurrence(onOrAfter: d('2026-12-15'))?.iso, '2026-12-15');
    expect(s.nextOccurrence(onOrAfter: d('2026-12-16'))?.iso, '2027-01-15');
  });
}
