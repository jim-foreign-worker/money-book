import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/billing.dart';
import '../services/cloud.dart';
import 'session.dart';

/// 스토어 결제. 서버가 없거나(로그인 못 하는 앱) 이 기기에 키가 없으면 null.
final billingProvider = Provider<Billing?>((ref) {
  if (ref.watch(cloudProvider) == null) return null;
  final key = BillingConfig.apiKey;
  return key == null ? null : RevenueCatBilling(key);
});

/// 로그인한 계정과 스토어 구매를 묶어 둔다(MoneyBookApp 이 지켜본다). 실패해도 앱은 그대로 쓴다.
final billingAccountSyncProvider = Provider<void>((ref) {
  final billing = ref.watch(billingProvider);
  if (billing == null) return;
  final userId = ref.watch(sessionProvider.select((s) => s.user?.id));
  unawaited((userId == null ? billing.logOut() : billing.logIn(userId)).catchError((Object e) {
    debugPrint('billing account sync failed ${e.runtimeType}');
  }));
});

/// 내 머니북 Plus 상태(서버가 정답). 로그인하지 않았으면 무료.
final plusStatusProvider = FutureProvider<PlusStatus>((ref) async {
  final cloud = ref.watch(cloudProvider);
  final userId = ref.watch(sessionProvider.select((s) => s.user?.id));
  if (cloud == null || userId == null) return PlusStatus.none;
  return cloud.myPlus();
});

/// 산 뒤 서버에 반영될 때까지(웹훅) 잠깐 기다린다. 반영되면 true.
Future<bool> waitForPlus(CloudService cloud, {bool Function(PlusStatus)? done, int tries = 6, Duration every = const Duration(seconds: 2)}) async {
  final isDone = done ?? (s) => s.premium;
  for (var i = 0; i < tries; i++) {
    try {
      if (isDone(await cloud.myPlus())) return true;
    } catch (_) {}
    if (i < tries - 1) await Future<void>.delayed(every);
  }
  return false;
}
