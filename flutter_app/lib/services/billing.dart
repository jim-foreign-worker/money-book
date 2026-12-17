import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/services.dart' show PlatformException;
import 'package:purchases_flutter/purchases_flutter.dart';

import 'cloud.dart' show CloudException;
import 'cloud_config.dart';

/// 스토어 구독(RevenueCat). 머니북 Plus 를 App Store · Google Play · Mac App Store 에서 산다.
///
/// - 공개 SDK 키는 `cloud.<dev|prod>.json` 의 MB_RC_APPLE_KEY(appl_…) / MB_RC_GOOGLE_KEY(goog_…)에서 넣는다.
///   개발용 앱은 MB_RC_TEST_KEY(RevenueCat Test Store, test_…)가 있으면 그것을 먼저 쓴다(스토어 없이 시험 구매).
///   운영용은 시험 키를 절대 쓰지 않는다. 키가 없거나 Windows 면 구독 화면은 '이 기기에서는 살 수 없음'만 보인다.
/// - 앱 사용자 ID 는 Supabase user id 다(로그인한 뒤에만 산다). 산 결과는 RevenueCat 웹훅이 서버 entitlements 에 적고,
///   Plus 인지는 언제나 서버(my_plus)로 판단한다. 첫 출시에는 가족 초대가 무료라 서버가 막지 않는다(유료로 바꿀 때 accept_invite 에서 막는다).
class BillingConfig {
  static const _appleKey = String.fromEnvironment('MB_RC_APPLE_KEY');
  static const _googleKey = String.fromEnvironment('MB_RC_GOOGLE_KEY');
  static const _testKey = String.fromEnvironment('MB_RC_TEST_KEY');

  /// 홈페이지에서 받는 Mac 앱(tool/mac_release.sh, MB_DISTRIBUTION=direct). App Store 밖이라 앱 안 구매가 안 된다.
  static const directDownload = String.fromEnvironment('MB_DISTRIBUTION') == 'direct';

  static bool get platformSupported =>
      !kIsWeb && (Platform.isIOS || Platform.isAndroid || (Platform.isMacOS && !directDownload));

  /// 이 기기에서 쓸 키. 없으면 null(구독 안 함).
  static String? get apiKey => platformSupported
      ? keyFor(isAndroid: Platform.isAndroid, isDev: CloudConfig.isDev, apple: _appleKey, google: _googleKey, test: _testKey)
      : null;

  static String? keyFor({
    required bool isAndroid,
    required bool isDev,
    required String apple,
    required String google,
    required String test,
  }) {
    if (isDev && test.isNotEmpty) return test;
    final key = isAndroid ? google : apple;
    if (key.isEmpty) return null;
    if (!isDev && key.startsWith('test_')) return null;  // 운영에 시험 키가 잘못 들어가도 쓰지 않는다
    return key;
  }
}

enum PlanPeriod { monthly, annual, lifetime, other }

/// 고를 수 있는 상품 하나. price 는 스토어가 사용자 통화로 만든 글자(예: ₩3,300).
class PlanOption {
  const PlanOption({required this.id, required this.period, required this.price, this.handle});
  final String id;
  final PlanPeriod period;
  final String price;

  /// 실제 구매에 넘길 스토어 쪽 객체(테스트에서는 없음).
  final Object? handle;
}

enum BuyResult { purchased, cancelled, pending }

/// 스토어 결제. 테스트는 가짜로 바꾼다.
abstract class Billing {
  /// 이 기기의 구매를 계정에 묶는다. 로그인할 때마다 부른다.
  Future<void> logIn(String userId);
  Future<void> logOut();
  Future<List<PlanOption>> plans();
  Future<BuyResult> buy(PlanOption plan);

  /// 예전에 산 것을 이 계정으로 다시 가져온다(스토어 규칙상 버튼이 있어야 한다).
  Future<void> restore();

  /// 스토어의 구독 관리 화면 주소. 모르면 null.
  Future<String?> managementUrl();
}

class RevenueCatBilling implements Billing {
  RevenueCatBilling(this._apiKey);
  final String _apiKey;
  Future<void>? _configured;

  Future<void> _ready() => _configured ??= Purchases.configure(PurchasesConfiguration(_apiKey));

  /// 계정 묶기·풀기는 부른 순서대로 하나씩 한다. 로그아웃 뒤 바로 로그인하면 두 호출이 겹쳐
  /// 로그아웃이 나중에 끝나고 익명 상태로 남을 수 있다(그때 산 것은 웹훅이 계정을 못 찾는다).
  Future<void> _accountQueue = Future.value();
  Future<void> _inOrder(Future<void> Function() run) {
    final next = _accountQueue.then((_) => run());
    _accountQueue = next.catchError((Object _) {});
    return next;
  }

  static Future<T> _guard<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on PlatformException catch (e) {
      final code = PurchasesErrorHelper.getErrorCode(e);
      debugPrint('billing error $code');
      throw CloudException(switch (code) {
        PurchasesErrorCode.networkError => '인터넷 연결을 확인해 주세요',
        PurchasesErrorCode.purchaseNotAllowedError => '이 기기에서는 구매할 수 없습니다(구입 제한 설정을 확인해 주세요)',
        PurchasesErrorCode.productAlreadyPurchasedError => '이미 산 상품입니다. 구매 복원을 눌러 주세요',
        PurchasesErrorCode.receiptAlreadyInUseError => '이 스토어 계정의 구매는 다른 머니북 계정에서 쓰고 있습니다',
        _ => '스토어와 연결하지 못했습니다. 잠시 뒤 다시 해 주세요',
      });
    }
  }

  @override
  Future<void> logIn(String userId) => _inOrder(() => _guard(() async {
        await _ready();
        await Purchases.logIn(userId);
      }));

  @override
  Future<void> logOut() => _inOrder(() => _guard(() async {
        await _ready();
        if (!await Purchases.isAnonymous) await Purchases.logOut();
      }));

  @override
  Future<List<PlanOption>> plans() => _guard(() async {
        await _ready();
        final packages = (await Purchases.getOfferings()).current?.availablePackages ?? const <Package>[];
        return [
          for (final p in packages)
            PlanOption(
              id: p.identifier,
              period: switch (p.packageType) {
                PackageType.monthly => PlanPeriod.monthly,
                PackageType.annual => PlanPeriod.annual,
                PackageType.lifetime => PlanPeriod.lifetime,
                _ => PlanPeriod.other,
              },
              price: p.storeProduct.priceString,
              handle: p,
            ),
        ];
      });

  @override
  Future<BuyResult> buy(PlanOption plan) async {
    await _ready();
    try {
      await Purchases.purchase(PurchaseParams.package(plan.handle! as Package));
      return BuyResult.purchased;
    } on PlatformException catch (e) {
      final code = PurchasesErrorHelper.getErrorCode(e);
      if (code == PurchasesErrorCode.purchaseCancelledError) return BuyResult.cancelled;
      if (code == PurchasesErrorCode.paymentPendingError) return BuyResult.pending;
      return _guard(() => Future.error(e));
    }
  }

  @override
  Future<void> restore() => _guard(() async {
        await _ready();
        await Purchases.restorePurchases();
      });

  @override
  Future<String?> managementUrl() => _guard(() async {
        await _ready();
        return (await Purchases.getCustomerInfo()).managementURL;
      });
}
