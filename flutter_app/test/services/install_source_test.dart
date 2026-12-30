import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/services/analytics.dart';
import 'package:money_book/services/install_source.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('utm 값만 남기고, 형식이 다르면 other', () {
    expect(installSourceProps('utm_source=cafe&utm_campaign=jan-2027'), {'source': 'cafe', 'campaign': 'jan-2027'});
    expect(installSourceProps('utm_source=google-play&utm_medium=organic'), {'source': 'google-play'});
    expect(installSourceProps('gclid=abc123&email=a@b.c'), {'source': 'other'});
    expect(installSourceProps('utm_source=%EB%84%A4%EC%9D%B4%EB%B2%84&utm_campaign=${'a' * 41}'), {'source': 'other', 'campaign': 'other'});
    expect(installSourceProps('utm_source=(not%20set)'), {'source': 'other'});
    expect(installSourceProps('%E0%A4%A'), {'source': 'other'});
    expect(installSourceProps(''), {'source': 'other'});
  });

  test('Android 에서만, 한 번만 보낸다. 읽지 못하면 보내지 않는다', () async {
    SharedPreferences.setMockInitialValues({});
    final sent = <Map<String, Object?>>[];
    final a = Analytics.instance..resetForTest();
    a.configure(prefs: await SharedPreferences.getInstance(), send: (e) async => (sent..addAll(e)).length, platform: 'test');
    const channel = MethodChannel('moneybook/install_referrer');
    String? answer;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => answer);
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
      a.resetForTest();
    });

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await trackInstallSource();
    answer = 'utm_source=cafe';
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await trackInstallSource();
    await a.flush();
    expect(sent, isEmpty);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await trackInstallSource();
    await trackInstallSource();
    await a.flush();
    expect(sent.single['name'], 'install_source');
    expect(sent.single['props'], {'source': 'cafe'});
  });
}
