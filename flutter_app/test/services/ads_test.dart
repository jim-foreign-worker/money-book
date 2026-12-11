import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/services/ads.dart';

void main() {
  bool show({bool platform = true, String? unit = 'unit', bool child = false, bool? noAds = false}) =>
      shouldShowAds(platformSupported: platform, bannerUnit: unit, isChild: child, noAds: noAds);

  test('휴대폰·일반 계정은 광고를 보인다', () => expect(show(), isTrue));
  test('데스크톱(Mac·Windows)은 광고 없음', () => expect(show(platform: false), isFalse));
  test('자녀 화면은 광고 없음', () => expect(show(child: true), isFalse));
  test('관리자가 끈 계정은 광고 없음', () => expect(show(noAds: true), isFalse));
  test('광고 없음 여부를 아직 모르면 보이지 않는다(깜빡임 방지)', () => expect(show(noAds: null), isFalse));
  test('광고 단위가 없으면 광고 없음', () => expect(show(unit: null), isFalse));

  test('개발용 앱은 언제나 Google 시험 광고', () {
    expect(AdsConfig.bannerUnitFor(isAndroid: true, isDev: true, configured: 'real'), contains('3940256099942544'));
    expect(AdsConfig.bannerUnitFor(isAndroid: false, isDev: true, configured: ''), contains('3940256099942544'));
  });
  test('운영용은 넣은 값, 없으면 광고 안 함', () {
    expect(AdsConfig.bannerUnitFor(isAndroid: true, isDev: false, configured: 'ca-app-pub-1/2'), 'ca-app-pub-1/2');
    expect(AdsConfig.bannerUnitFor(isAndroid: false, isDev: false, configured: ''), isNull);
  });
}
