import 'dart:async';

import 'package:flutter/foundation.dart' show TargetPlatform, debugPrint, defaultTargetPlatform;
import 'package:flutter/services.dart';

import 'analytics.dart';

/// 설치한 경로(Android 만). Play 스토어 링크에 붙인 utm_source·utm_campaign 만 남기고 원문은 저장하지 않는다.
/// iPhone 에는 같은 기능이 없다: App Store 캠페인 링크의 합계로 본다. IP·기기 정보로 추정하지 않는다.
const _channel = MethodChannel('moneybook/install_referrer');

final _id = RegExp(r'^[a-z0-9_-]{1,40}$');

/// Play 가 준 글자에서 구분값만. 형식이 다르면 other, 캠페인은 없으면 뺀다.
Map<String, String> installSourceProps(String referrer) {
  Map<String, String> q;
  try {
    q = Uri.splitQueryString(referrer);
  } catch (_) {
    q = const {};
  }
  String clean(String? v) => v != null && _id.hasMatch(v) ? v : 'other';
  final campaign = q['utm_campaign'];
  return {'source': clean(q['utm_source']), if (campaign != null && campaign.isNotEmpty) 'campaign': clean(campaign)};
}

/// 새로 설치한 뒤 첫 실행 때 한 번 부른다(main).
Future<void> trackInstallSource() async {
  if (defaultTargetPlatform != TargetPlatform.android) return;
  try {
    final referrer = await _channel.invokeMethod<String>('get');
    if (referrer != null && referrer.isNotEmpty) Analytics.instance.trackOnce('install_source', installSourceProps(referrer));
  } catch (e) {
    debugPrint('install referrer failed ${e.runtimeType}'); // Play 없이 설치한 기기 등
  }
}

/// 첫 실행을 센다. 새로 설치한 기기면 설치한 경로도 읽는다. 동의를 기다리는 동안에는 아무것도 하지 않는다.
void startAnalytics() {
  if (Analytics.instance.firstOpened()) unawaited(trackInstallSource());
}

/// 사용 통계를 보낼지 정한다(동의 카드와 설정). 동의를 기다리던 기기가 동의하면 그때부터 센다.
Future<void> setAnalyticsConsent(bool agree) async {
  final waiting = Analytics.instance.undecided;
  await Analytics.instance.setOff(!agree);
  if (!waiting || !agree) return;
  startAnalytics();
  Analytics.instance.appOpened();
}
