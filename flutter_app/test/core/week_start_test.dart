import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/core/week_start.dart';

void main() {
  test('지역에 따라 주 시작 요일이 정해진다', () {
    expect(firstWeekdayFor(countryCode: 'KR', languageCode: 'ko'), DateTime.sunday);
    expect(firstWeekdayFor(countryCode: 'US', languageCode: 'en'), DateTime.sunday);
    expect(firstWeekdayFor(countryCode: 'VN', languageCode: 'vi'), DateTime.monday);
    expect(firstWeekdayFor(countryCode: 'GB', languageCode: 'en'), DateTime.monday);
    expect(firstWeekdayFor(countryCode: 'au', languageCode: 'en'), DateTime.monday);
    expect(firstWeekdayFor(countryCode: 'AE', languageCode: 'ar'), DateTime.saturday);
  });

  test('지역을 모르면 언어로 짐작한다', () {
    expect(firstWeekdayFor(languageCode: 'ko'), DateTime.sunday);
    expect(firstWeekdayFor(languageCode: 'vi'), DateTime.monday);
    expect(firstWeekdayFor(countryCode: '', languageCode: 'en'), DateTime.sunday);
  });

  test('달력 앞 빈칸과 칸별 요일', () {
    // 2026-12-01 은 화요일(2).
    expect(leadingBlankDays(firstDayWeekday: DateTime.tuesday, firstWeekday: DateTime.sunday), 2);
    expect(leadingBlankDays(firstDayWeekday: DateTime.tuesday, firstWeekday: DateTime.monday), 1);
    expect(leadingBlankDays(firstDayWeekday: DateTime.monday, firstWeekday: DateTime.monday), 0);
    expect(leadingBlankDays(firstDayWeekday: DateTime.sunday, firstWeekday: DateTime.monday), 6);
    expect([for (var c = 0; c < 7; c++) weekdayOfColumn(c, DateTime.monday)], [1, 2, 3, 4, 5, 6, 7]);
    expect([for (var c = 0; c < 7; c++) weekdayOfColumn(c, DateTime.sunday)], [7, 1, 2, 3, 4, 5, 6]);
  });
}
