import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/services/analytics.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 사용 통계: 값 없이 이름·짧은 구분값만, 자녀·끈 기기는 보내지 않는다, 못 보내면 모아 둔다.
void main() {
  late SharedPreferences prefs;
  late List<Map<String, Object?>> sent;
  var fail = false;
  final a = Analytics.instance;

  Future<int> send(List<Map<String, Object?>> events) async {
    if (fail) throw Exception('offline');
    sent.addAll(events);
    return events.length;
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    sent = [];
    fail = false;
    a.resetForTest();
    a.configure(prefs: prefs, send: send, platform: 'test');
    a.lang = 'ko';
  });

  test('보내는 내용: 기기 id·이름·구분값·플랫폼·언어·버전·시각', () async {
    a.track('transaction_added', {'source': 'quick'});
    await a.flush();
    expect(sent, hasLength(1));
    final e = sent.single;
    expect(e['name'], 'transaction_added');
    expect(e['props'], {'source': 'quick'});
    expect(e['platform'], 'test');
    expect(e['lang'], 'ko');
    expect(e['app_version'], appVersion);
    expect(e['device_id'], matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
    expect(e['at'], endsWith('Z'));
    expect(e.keys.toSet(), {'device_id', 'name', 'props', 'platform', 'lang', 'app_version', 'at'});
  });

  test('기기 id 는 한 번 만들고 계속 같다', () async {
    a.track('app_open');
    a.track('home_ready');
    await a.flush();
    expect(sent[0]['device_id'], sent[1]['device_id']);
  });

  test('못 보내면 모아 두었다가 다음에 보낸다', () async {
    fail = true;
    a.track('first_open');
    await a.flush();
    expect(sent, isEmpty);
    fail = false;
    await a.flush();
    expect(sent.map((e) => e['name']), ['first_open']);
    await a.flush();
    expect(sent, hasLength(1)); // 보낸 것은 지운다
  });

  test('자녀 계정은 보내지 않고 모아 둔 것도 버린다', () async {
    fail = true;
    a.track('first_open');
    await a.flush();
    a.child = true;
    a.track('app_open');
    fail = false;
    await a.flush();
    expect(sent, isEmpty);
    a.child = false;
    await a.flush();
    expect(sent, isEmpty);
  });

  test('끄면 보내지 않고 모아 둔 것도 버린다', () async {
    fail = true;
    a.track('first_open');
    await a.flush();
    await a.setOff(true);
    expect(a.off, isTrue);
    a.track('app_open');
    fail = false;
    await a.flush();
    expect(sent, isEmpty);
    await a.setOff(false);
    a.track('app_open');
    await a.flush();
    expect(sent.map((e) => e['name']), ['app_open']);
  });

  test('처음 한 번만 · 하루 한 번만', () async {
    a.trackOnce('first_open');
    a.trackOnce('first_open');
    a.appOpened();
    a.appOpened();
    await a.flush();
    expect(sent.map((e) => e['name']), ['first_open', 'app_open']);
  });

  test('서버 없는 빌드(send 없음)에서는 아무것도 하지 않는다', () async {
    a.resetForTest();
    a.configure(prefs: prefs, send: null, platform: 'test');
    a.track('first_open');
    await a.flush();
    expect(prefs.getStringList('analytics.queue'), isNull);
  });

  test('appVersion 이 pubspec.yaml 의 version 과 같다', () {
    final line = File('pubspec.yaml').readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
    expect(line.split(':')[1].trim().split('+').first, appVersion);
  });
}
