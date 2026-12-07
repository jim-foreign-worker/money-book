import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/services/shortfall_notifications.dart';

/// 결제 계좌 잔액 부족 알림: 카드·결제일마다 한 번, 9~21시에만, 채우면 거둔다.
void main() {
  ShortfallAlert alert(String key) => ShortfallAlert(key: key, title: 't', body: 'b');
  final noon = DateTime(2026, 12, 7, 12);
  final night = DateTime(2026, 12, 7, 22);

  test('새로 모자라면 띄우고 기억한다', () {
    final p = planShortfallAlerts('h', [alert('h:a:1')], const [], noon);
    expect(p.show.map((a) => a.key), ['h:a:1']);
    expect(p.cancel, isEmpty);
    expect(p.keep, isEmpty);
  });

  test('이미 띄운 것은 다시 띄우지 않는다', () {
    final p = planShortfallAlerts('h', [alert('h:a:1')], const ['h:a:1'], noon);
    expect(p.show, isEmpty);
    expect(p.keep, ['h:a:1']);
  });

  test('밤에는 띄우지 않고 기억하지도 않는다(아침에 띄운다)', () {
    final p = planShortfallAlerts('h', [alert('h:a:1')], const [], night);
    expect(p.show, isEmpty);
    expect(p.keep, isEmpty);
    expect(isAlertHour(DateTime(2026, 12, 8, 9)), isTrue);
    expect(isAlertHour(DateTime(2026, 12, 8, 8, 59)), isFalse);
    expect(isAlertHour(DateTime(2026, 12, 8, 21)), isFalse);
  });

  test('채웠거나 결제일이 지나 목록에서 빠지면 거두고 잊는다(밤에도)', () {
    final p = planShortfallAlerts('h', [alert('h:b:2')], const ['h:a:1', 'h:b:2'], night);
    expect(p.cancel, ['h:a:1']);
    expect(p.keep, ['h:b:2']);
  });

  test('다른 가계부의 알림은 거두지도 잊지도 않는다', () {
    final p = planShortfallAlerts('h', const [], const ['other:c:3', 'h:a:1'], noon);
    expect(p.cancel, ['h:a:1']);
    expect(p.keep, ['other:c:3']);
    expect(shortfallAlertKey('h', 'a', 1), 'h:a:1');
  });

  test('알림 id 는 늘 같고 양수다', () {
    expect(alertId('card-1:20000'), alertId('card-1:20000'));
    expect(alertId('card-1:20000'), isNot(alertId('card-1:20031')));
    expect(alertId('x' * 200), greaterThanOrEqualTo(0));
  });
}
