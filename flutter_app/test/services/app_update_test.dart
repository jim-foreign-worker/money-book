import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/services/app_update.dart';

void main() {
  String feed({Object? latest = '1.0.10', Object? minimum = '1.0.3', String url = 'https://apps.apple.com/app/id1', String platform = 'ios', Object? from}) =>
      jsonEncode({
        'version': 1,
        'platforms': {
          platform: {'latest': latest, 'minimum': minimum, 'url': url, 'minimumFrom': ?from},
        },
      });
  AppUpdate? ios(String body, String current, {String? dismissed}) =>
      AppUpdate.evaluate(body, platform: 'ios', current: current, dismissed: dismissed);

  test('minimum 보다 낮으면 강제, latest 보다 낮으면 안내, 같거나 높으면 없음', () {
    expect(ios(feed(), '1.0.2')!.required, isTrue);
    expect(ios(feed(), '1.0.3')!.required, isFalse);
    expect(ios(feed(), '1.0.9')!.latest, '1.0.10', reason: '숫자로 견준다(9 < 10)');
    expect(ios(feed(), '1.0.10'), isNull);
    expect(ios(feed(latest: '1.1'), '1.1.0'), isNull);
    expect(ios(feed(), '1.1.0'), isNull);
  });

  test('닫은 버전은 다시 안내하지 않지만 강제는 닫을 수 없다', () {
    expect(ios(feed(), '1.0.3', dismissed: '1.0.10'), isNull);
    expect(ios(feed(), '1.0.3', dismissed: '1.0.9'), isNotNull);
    expect(ios(feed(), '1.0.2', dismissed: '1.0.10')!.required, isTrue);
  });

  test('잘못 적은 내용으로 앱을 막지 않는다', () {
    expect(ios(feed(minimum: '2.0.0'), '1.0.5')!.required, isFalse, reason: '받을 수 없는 버전은 강제하지 않는다');
    expect(ios(feed(minimum: null), '1.0.2')!.required, isFalse);
    expect(ios(feed(latest: 'abc'), '1.0.2'), isNull);
    expect(ios(feed(url: 'http://example.com'), '1.0.2'), isNull);
    expect(ios(feed(platform: 'android'), '1.0.2'), isNull);
    expect(ios('<html>', '1.0.2'), isNull);
    expect(ios('{"version":2,"platforms":{}}', '1.0.2'), isNull);
  });

  test('강제 시작 날짜: 그전에는 닫을 수 있는 안내, 그날 0시부터 강제', () {
    AppUpdate? at(DateTime now, {Object from = '2027-01-10', String? dismissed}) =>
        AppUpdate.evaluate(feed(from: from), platform: 'ios', current: '1.0.2', dismissed: dismissed, now: now);
    final before = DateTime(2027, 1, 9, 23, 59), start = DateTime(2027, 1, 10);
    expect(at(before)!.required, isFalse);
    expect(at(before, dismissed: '1.0.10'), isNull);
    expect(at(start)!.required, isTrue);
    expect(at(start, dismissed: '1.0.10')!.required, isTrue, reason: '안내를 닫았어도 그날부터는 강제');
    for (final wrong in ['2027-1-10', '2027-02-30', '10/01/2027', '', 20270110]) {
      expect(at(DateTime(2030), from: wrong)!.required, isFalse, reason: '잘못 적은 날짜 $wrong 로 막지 않는다');
    }
  });

  test('Mac 은 강제할 때만(안내는 Sparkle 이 한다)', () {
    AppUpdate? mac(String current) => AppUpdate.evaluate(feed(platform: 'macos'), platform: 'macos', current: current);
    expect(mac('1.0.3'), isNull);
    expect(mac('1.0.2')!.required, isTrue);
  });

  test('홈페이지에 올릴 파일이 올바르다', () {
    final body = File('../website/src/app/version.json').readAsStringSync();
    final platforms = (jsonDecode(body) as Map)['platforms'] as Map<String, dynamic>;
    for (final MapEntry(key: name, value: entry) in platforms.entries) {
      // 먼 날짜로 보아, 강제 시작 날짜가 적혀 있어도 형식이 맞는지 확인한다.
      final old = AppUpdate.evaluate(body, platform: name, current: '0.0.1', now: DateTime(2100));
      expect(old?.required, isTrue, reason: '$name: latest·minimum·url 이 읽히고 minimum <= latest');
      expect(AppUpdate.evaluate(body, platform: name, current: entry['latest'] as String), isNull);
    }
  });
}
