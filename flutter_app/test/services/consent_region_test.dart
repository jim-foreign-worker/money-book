import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/services/consent_region.dart';

/// 2026년 유럽 서머타임은 3월 29일 01:00 UTC 에 시작한다.
Duration Function(DateTime) _europe(int winterHours) => (utc) {
      final summer = !utc.isBefore(DateTime.utc(2026, 3, 29, 1)) && utc.isBefore(DateTime.utc(2026, 10, 25, 1));
      return Duration(hours: winterHours + (summer ? 1 : 0));
    };
Duration Function(DateTime) _fixed(int hours) => (_) => Duration(hours: hours);

void main() {
  bool need(List<String?> countries, Duration Function(DateTime) zone) => consentRegion(countries, offsetAt: zone, year: 2026);

  test('유럽 시간대에서는 언어·지역 설정과 관계없이 동의를 받는다', () {
    for (final winter in [-1, 0, 1, 2]) {
      expect(need(['KR'], _europe(winter)), isTrue);
      expect(need([null], _europe(winter)), isTrue);
    }
  });

  test('EEA·영국·스위스 지역 설정이면 시간대와 관계없이 동의를 받는다', () {
    for (final c in ['DE', 'FR', 'IS', 'LI', 'NO', 'GB', 'CH', 'RE', 'de']) {
      expect(need([c], _fixed(7)), isTrue, reason: c);
    }
    expect(need(['KR', 'FR'], _fixed(9)), isTrue);
  });

  test('시간대를 알 수 없으면(UTC) 동의를 받는다', () => expect(need([null], _fixed(0)), isTrue));

  test('다른 나라는 지금 그대로다', () {
    expect(need(['KR'], _fixed(9)), isFalse);
    expect(need(['VN'], _fixed(7)), isFalse);
    expect(need(['TR'], _fixed(3)), isFalse);
    expect(need(['RU'], _fixed(3)), isFalse);
    expect(need(['BR'], _fixed(-3)), isFalse);
    expect(need([], _fixed(9)), isFalse);
    // 미국 서머타임은 3월 둘째 일요일에 시작한다.
    expect(need(['US'], (utc) => Duration(hours: utc.isBefore(DateTime.utc(2026, 3, 8, 7)) ? -5 : -4)), isFalse);
  });
}
