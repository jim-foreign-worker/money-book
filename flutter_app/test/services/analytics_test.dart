import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/services/analytics.dart';
import 'package:money_book/services/install_source.dart';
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
    expect(e['tz'], DateTime.now().timeZoneOffset.inMinutes);
    expect(e.keys.toSet(), {'device_id', 'name', 'props', 'platform', 'lang', 'app_version', 'at', 'tz', 'eid'});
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

  test('기능 사용은 기능마다 하루 한 번, 자녀·끈 기기는 보내지 않는다', () async {
    a.featureUsed('budget');
    a.featureUsed('budget');
    a.featureUsed('rates');
    await a.flush();
    expect([for (final e in sent) e['props']], [{'feature': 'budget'}, {'feature': 'rates'}]);
    await prefs.setString('analytics.feature.budget', '2000-1-1');
    a.featureUsed('budget');
    await a.flush();
    expect(sent, hasLength(3));

    a.child = true;
    a.featureUsed('export');
    a.child = false;
    await a.setOff(true);
    a.featureUsed('export');
    await a.setOff(false);
    await a.flush();
    expect(sent, hasLength(3));
  });

  test('어떻게 알게 됐는지: 새로 설치한 기기의 첫 거래 뒤 한 번만 묻는다', () async {
    expect(a.firstOpened(), isTrue);
    expect(a.firstOpened(), isFalse);
    expect(a.askHeardFrom.value, isFalse);
    a.transactionAdded('manual');
    expect(a.askHeardFrom.value, isTrue);

    // 답하지 않고 앱을 껐다 켜도 다시 묻고, 통계를 끄면 묻지 않는다.
    a.resetForTest();
    a.configure(prefs: prefs, send: send, platform: 'test');
    expect(a.askHeardFrom.value, isTrue);
    await a.setOff(true);
    expect(a.askHeardFrom.value, isFalse);
    a.answerHeardFrom('friend');
    await a.setOff(false);
    expect(a.askHeardFrom.value, isTrue);

    a.answerHeardFrom('friend');
    a.answerHeardFrom('store');
    a.transactionAdded('manual');
    expect(a.askHeardFrom.value, isFalse);
    await a.flush();
    expect([for (final e in sent) if (e['name'] == 'heard_from') e['props']], [{'answer': 'friend'}]);
  });

  test('이 버전 전에 설치한 기기에는 묻지 않는다', () async {
    await prefs.setBool('analytics.once.first_open', true);
    expect(a.firstOpened(), isFalse);
    a.transactionAdded('manual');
    expect(a.askHeardFrom.value, isFalse);
  });

  group('동의가 필요한 곳', () {
    var needed = true;
    void start() {
      a.resetForTest();
      a.configure(prefs: prefs, send: send, platform: 'test', consentNeeded: () => needed);
      startAnalytics();
      a.appOpened();
    }

    setUp(() => needed = true);
    List<Object?> names() => [for (final e in sent) e['name']];

    test('답하기 전에는 보내지도 모으지도 않는다. 기기 번호도 만들지 않는다', () async {
      start();
      a.track('login_shown');
      a.featureUsed('budget');
      a.transactionAdded('manual');
      await a.flush();
      expect(a.askConsent.value, isTrue);
      expect(a.askHeardFrom.value, isFalse);
      expect(a.off, isTrue);
      expect(sent, isEmpty);
      expect(prefs.getKeys(), isEmpty);
      // 다시 켜도 같다.
      start();
      await a.flush();
      expect(a.askConsent.value, isTrue);
      expect(sent, isEmpty);
      expect(prefs.getKeys(), isEmpty);
    });

    test('동의하면 그때부터 첫 실행으로 센다', () async {
      start();
      await setAnalyticsConsent(true);
      expect(a.askConsent.value, isFalse);
      expect(a.off, isFalse);
      await pumpEventQueue(); // 앱을 연 기록을 보내는 중이면 끝날 때까지
      a.transactionAdded('manual');
      expect(a.askHeardFrom.value, isTrue);
      await a.flush();
      expect(names(), ['first_open', 'app_open', 'transaction_added']);
      start();
      await a.flush();
      expect(names(), hasLength(3));
    });

    test('거절하면 다시 묻지 않고 보내지 않는다. 나중에 설정에서 바꿀 수 있다', () async {
      start();
      await setAnalyticsConsent(false);
      start();
      a.track('import_done');
      await a.flush();
      expect(a.askConsent.value, isFalse);
      expect(sent, isEmpty);
      expect(prefs.getString('analytics.device'), isNull);
      await setAnalyticsConsent(true);
      a.track('import_done');
      await a.flush();
      expect(names(), ['import_done']);
      await setAnalyticsConsent(false);
      a.track('import_done');
      await a.flush();
      expect(names(), hasLength(1));
    });

    test('이미 쓰던 기기도 동의 전에는 보내지 않고, 모아 둔 것은 버린다', () async {
      needed = false;
      fail = true;
      start();
      await a.flush();
      expect(prefs.getStringList('analytics.queue'), isNotEmpty);
      fail = false;
      needed = true;
      start();
      await a.flush();
      expect(a.askConsent.value, isTrue);
      expect(sent, isEmpty);
      expect(prefs.getStringList('analytics.queue'), isNull);
    });

    test('전에 꺼 둔 기기에는 묻지 않는다', () async {
      await prefs.setBool(Analytics.offKey, true);
      start();
      expect(a.askConsent.value, isFalse);
      expect(a.off, isTrue);
    });

    test('다른 나라에서 쓰다 유럽으로 가면 앱을 다시 열 때 묻고, 돌아오면 전과 같다', () async {
      needed = false;
      start();
      await a.flush();
      expect(a.askConsent.value, isFalse);
      sent.clear();
      needed = true;
      a.track('import_done');
      a.appOpened();
      await a.flush();
      expect(a.askConsent.value, isTrue);
      expect(sent, isEmpty);
      needed = false;
      a.track('import_done');
      await a.flush();
      expect(names(), ['import_done']);
    });
  });

  test('로그인 중(hold)에는 모으기만, 자녀로 밝혀지면 버린다', () async {
    a.hold();
    a.track('login_done');
    await a.flush();
    expect(sent, isEmpty);
    a.child = true;
    a.release();
    await a.flush();
    expect(sent, isEmpty);
  });

  test('로그인 중(hold)에 모은 것은 자녀가 아니면 풀 때 보낸다', () async {
    a.hold();
    a.track('login_done');
    await a.flush();
    expect(sent, isEmpty);
    a.child = false;
    a.release();
    await Future<void>.delayed(Duration.zero);
    await a.flush();
    expect(sent.map((e) => e['name']), ['login_done']);
  });

  test('보내는 동안 대기열이 넘쳐 앞이 잘려도 보낸 줄만 지운다', () async {
    final gate = Completer<void>();
    a.resetForTest();
    a.configure(prefs: prefs, platform: 'test', send: (events) async {
      await gate.future;
      sent.addAll(events);
      return events.length;
    });
    for (var i = 0; i < 200; i++) {
      a.track('transaction_added', {'i': '$i'});
    }
    final f = a.flush(); // 앞 50개를 보내는 중
    for (var i = 200; i < 260; i++) {
      a.track('transaction_added', {'i': '$i'}); // 200개를 넘어 앞 60개가 잘린다
    }
    gate.complete();
    await f;
    final ids = sent.map((e) => (e['props'] as Map)['i']).toList();
    expect(ids.toSet().length, ids.length); // 같은 줄을 두 번 보내지 않는다
    expect(ids, contains('259'));
    expect(ids, contains('60')); // 잘리고 남은 첫 줄도 지워지지 않고 보낸다
  });

  test('꺼 둔 동안의 첫 실행은 나중에 켜도 다시 세지 않는다', () async {
    await a.setOff(true);
    a.trackOnce('first_open');
    await a.setOff(false);
    a.trackOnce('first_open');
    await a.flush();
    expect(sent, isEmpty);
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
