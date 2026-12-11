import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'cloud_config.dart';

/// 광고(Google AdMob). 휴대폰(Android·iPhone·iPad)에서만, 비맞춤 광고만.
///
/// - 광고 단위 ID 는 `cloud.<dev|prod>.json` 의 MB_ADMOB_ANDROID_BANNER / MB_ADMOB_IOS_BANNER 에서 넣는다(저장소에 적지 않는다).
/// - 개발용 앱은 언제나 Google 이 공개한 시험 광고를 쓴다(실제 광고를 눌러 계정이 정지되지 않게).
/// - 운영용인데 값이 없으면 광고를 보이지 않는다.
/// - 앱 ID(AndroidManifest·Info.plist)는 build.gradle.kts·xcconfig 가 같은 파일에서 넣는다.
class AdsConfig {
  static const _androidBanner = String.fromEnvironment('MB_ADMOB_ANDROID_BANNER');
  static const _iosBanner = String.fromEnvironment('MB_ADMOB_IOS_BANNER');

  // Google 공개 시험 광고 단위(https://developers.google.com/admob/flutter/test-ads).
  static const _testAndroidBanner = 'ca-app-pub-3940256099942544/6300978111';
  static const _testIosBanner = 'ca-app-pub-3940256099942544/2934735716';

  static bool get platformSupported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// 이 기기에서 쓸 배너 광고 단위. 없으면 null(광고 안 함).
  static String? get bannerUnit {
    if (!platformSupported) return null;
    return bannerUnitFor(isAndroid: Platform.isAndroid, isDev: CloudConfig.isDev,
        configured: Platform.isAndroid ? _androidBanner : _iosBanner);
  }

  static String? bannerUnitFor({required bool isAndroid, required bool isDev, required String configured}) {
    if (isDev) return isAndroid ? _testAndroidBanner : _testIosBanner;
    return configured.isEmpty ? null : configured;
  }
}

/// 광고를 보일지. 자녀 화면·광고 없음 계정·데스크톱에는 보이지 않는다.
bool shouldShowAds({
  required bool platformSupported,
  required String? bannerUnit,
  required bool isChild,
  required bool? noAds,
}) =>
    platformSupported && bannerUnit != null && !isChild && noAds == false;

/// 유럽 등 동의가 필요한 지역의 동의 창과 광고 SDK 시작. 한 번만 한다.
class Ads {
  Ads._();
  static final Ads instance = Ads._();

  Future<bool>? _ready;

  /// 광고를 요청해도 되면 true. 동의를 받지 못했거나 실패하면 false(광고 없이 앱은 그대로).
  Future<bool> ready() => _ready ??= _start();

  Future<bool> _start() async {
    try {
      final info = ConsentInformation.instance;
      final updated = Completer<void>();
      info.requestConsentInfoUpdate(ConsentRequestParameters(), () => updated.complete(), (_) => updated.complete());
      await updated.future;
      // 동의가 필요한 지역(EEA·영국 등)에서만 창이 뜬다. 다른 곳은 바로 넘어간다.
      final shown = Completer<void>();
      await ConsentForm.loadAndShowConsentFormIfRequired((_) => shown.complete());
      await shown.future;
      if (!await info.canRequestAds()) return false;
      // 13세 미만도 쓰는 앱(Play 가족 정책): 전체 이용가 광고만.
      await MobileAds.instance.updateRequestConfiguration(RequestConfiguration(maxAdContentRating: MaxAdContentRating.g));
      await MobileAds.instance.initialize();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 비맞춤 광고만 요청한다(추적 허용 창 없음, 가계부 내용은 광고에 쓰지 않음).
  static const request = AdRequest(nonPersonalizedAds: true);
}
