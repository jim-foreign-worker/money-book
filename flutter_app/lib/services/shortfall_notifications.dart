import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 결제 계좌 잔액 부족 알림 하나. 같은 [key](가계부·카드·결제일, [shortfallAlertKey])는 한 번만 띄운다.
class ShortfallAlert {
  const ShortfallAlert({required this.key, required this.title, required this.body});

  final String key;
  final String title;
  final String body;
}

/// 알림 key: 가계부를 앞에 붙여, 다른 가계부를 보고 있을 때 그 가계부의 알림을 건드리지 않게 한다.
String shortfallAlertKey(String householdId, String cardId, int payDayNumber) => '$householdId:$cardId:$payDayNumber';

/// 알림을 띄우는 시간: 9시부터 21시 전까지. 밤에는 깨우지 않고 다음에 앱이 확인할 때 띄운다.
bool isAlertHour(DateTime now) => now.hour >= 9 && now.hour < 21;

/// 알림 id: [key] 에서 늘 같은 값(FNV-1a, 31비트). Dart 의 hashCode 는 실행마다 같다는 보장이 없어 거둘 때 못 찾는다.
int alertId(String key) {
  var h = 0x811c9dc5;
  for (final c in key.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h & 0x7fffffff;
}

/// 무엇을 새로 띄우고, 무엇을 거두고, 무엇을 "띄웠음"으로 기억할지. [current] 는 [householdId] 가계부의 지금 목록.
///
/// - 지금 모자라는데 아직 안 띄운 것: 알림 시간이면 띄운다.
/// - 이 가계부에서 띄웠는데 이제 모자라지 않거나(채웠거나 결제일이 지남) 목록에서 빠진 것: 알림을 거두고 잊는다.
///   다시 모자라게 되면 다시 알린다.
/// - 다른 가계부의 것은 그대로 둔다(가계부를 바꿔 보는 동안 거뒀다가 돌아오면 다시 띄우지 않게).
({List<ShortfallAlert> show, List<String> cancel, List<String> keep}) planShortfallAlerts(
  String householdId,
  List<ShortfallAlert> current,
  List<String> notified,
  DateTime now,
) {
  final currentKeys = {for (final a in current) a.key};
  final done = notified.toSet();
  bool mine(String k) => k.startsWith('$householdId:');
  final show = isAlertHour(now) ? [for (final a in current) if (!done.contains(a.key)) a] : <ShortfallAlert>[];
  return (
    show: show,
    cancel: [for (final k in notified) if (mine(k) && !currentKeys.contains(k)) k],
    keep: [for (final k in notified) if (!mine(k) || currentKeys.contains(k)) k],
  );
}

/// 결제 계좌 잔액 부족을 휴대폰(iOS·Android)과 Mac 알림으로 알린다. 앱이 켜져 있을 때 확인한다(서버 푸시 없음).
/// 처음 알릴 일이 생겼을 때 한 번만 알림 권한을 묻는다. 그 뒤로는 묻지 않고, 꺼져 있으면 띄우지 않은 채 넘어간다.
class ShortfallNotifications {
  ShortfallNotifications._();

  static final instance = ShortfallNotifications._();

  static bool get supported => !kIsWeb && (Platform.isIOS || Platform.isAndroid || Platform.isMacOS);

  static const _prefsKey = 'shortfallAlertsNotified';
  static const _askedKey = 'shortfallAlertsPermissionAsked';
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _ready;
  bool _busy = false;
  (String, List<ShortfallAlert>, String)? _pending;

  Future<void> _init() => _ready ??= _plugin
      .initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
          macOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
      )
      .then((_) {});

  /// 알림을 띄워도 되나. 처음 한 번만 묻고, 그 뒤로는 지금 켜져 있는지만 본다(다시 묻는 창을 띄우지 않는다).
  Future<bool> _permitted(SharedPreferences prefs) async {
    if (prefs.getBool(_askedKey) ?? false) return await _enabled();
    await prefs.setBool(_askedKey, true);
    final granted = await (switch (defaultTargetPlatform) {
      TargetPlatform.android => _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission(),
      TargetPlatform.iOS => _plugin
          .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, sound: true),
      TargetPlatform.macOS => _plugin
          .resolvePlatformSpecificImplementation<MacOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, sound: true),
      _ => Future.value(false),
    });
    return granted ?? false;
  }

  Future<bool> _enabled() async {
    final enabled = await (switch (defaultTargetPlatform) {
      TargetPlatform.android =>
        _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.areNotificationsEnabled(),
      TargetPlatform.iOS => _plugin
          .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
          ?.checkPermissions()
          .then((p) => p?.isEnabled),
      TargetPlatform.macOS => _plugin
          .resolvePlatformSpecificImplementation<MacOSFlutterLocalNotificationsPlugin>()
          ?.checkPermissions()
          .then((p) => p?.isEnabled),
      _ => Future.value(false),
    });
    return enabled ?? false;
  }

  /// 로그아웃·탈퇴: 띄운 알림을 모두 거두고 기억도 지운다(다음 계정에 이어지지 않게).
  Future<void> clear() async {
    if (!supported) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if ((prefs.getStringList(_prefsKey) ?? const []).isNotEmpty) {
        await _init();
        await _plugin.cancelAll();
      }
      await prefs.remove(_prefsKey);
    } catch (e) {
      debugPrint('shortfall notification clear ${e.runtimeType}');
    }
  }

  /// [householdId] 가계부의 지금 모자라는 대금 목록([current])에 맞춰 알림을 띄우고 거둔다.
  /// [channelName] 은 Android 설정에 보이는 알림 종류 이름.
  Future<void> sync(String householdId, List<ShortfallAlert> current, {required String channelName, DateTime? now}) async {
    if (!supported) return;
    if (_busy) {
      _pending = (householdId, current, channelName); // 하던 것이 끝나면 가장 최근 목록으로 한 번 더 맞춘다.
      return;
    }
    _busy = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final notified = prefs.getStringList(_prefsKey) ?? const <String>[];
      final plan = planShortfallAlerts(householdId, current, notified, now ?? DateTime.now());
      if (plan.show.isEmpty && plan.cancel.isEmpty) return;
      await _init();
      for (final k in plan.cancel) {
        await _plugin.cancel(id: alertId(k));
      }
      final keep = [...plan.keep];
      // 알림이 꺼져 있으면 띄우지 않지만 띄운 것으로 기억한다(켜질 때까지 매번 다시 시도하지 않게).
      if (plan.show.isNotEmpty && !await _permitted(prefs)) {
        keep.addAll(plan.show.map((a) => a.key));
      } else if (plan.show.isNotEmpty) {
        final details = NotificationDetails(
          android: AndroidNotificationDetails('card_shortfall', channelName, importance: Importance.high),
          iOS: const DarwinNotificationDetails(),
          macOS: const DarwinNotificationDetails(),
        );
        for (final a in plan.show) {
          await _plugin.show(id: alertId(a.key), title: a.title, body: a.body, notificationDetails: details);
          keep.add(a.key);
        }
      }
      await prefs.setStringList(_prefsKey, keep);
    } catch (e) {
      debugPrint('shortfall notification ${e.runtimeType}');
    } finally {
      _busy = false;
      final next = _pending;
      _pending = null;
      if (next != null) await sync(next.$1, next.$2, channelName: next.$3);
    }
  }
}
