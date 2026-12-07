import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 결제 계좌 잔액 부족 알림 하나. 같은 [key](카드·결제일)는 한 번만 띄운다.
class ShortfallAlert {
  const ShortfallAlert({required this.key, required this.title, required this.body});

  final String key;
  final String title;
  final String body;
}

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

/// 무엇을 새로 띄우고, 무엇을 거두고, 무엇을 "띄웠음"으로 기억할지.
///
/// - 지금 모자라는데 아직 안 띄운 것: 알림 시간이면 띄운다.
/// - 띄웠는데 이제 모자라지 않거나(채웠거나 결제일이 지남) 목록에서 빠진 것: 알림을 거두고 잊는다.
///   다시 모자라게 되면 다시 알린다.
({List<ShortfallAlert> show, List<String> cancel, List<String> keep}) planShortfallAlerts(
  List<ShortfallAlert> current,
  List<String> notified,
  DateTime now,
) {
  final currentKeys = {for (final a in current) a.key};
  final done = notified.toSet();
  final show = isAlertHour(now) ? [for (final a in current) if (!done.contains(a.key)) a] : <ShortfallAlert>[];
  return (
    show: show,
    cancel: [for (final k in notified) if (!currentKeys.contains(k)) k],
    keep: [for (final k in notified) if (currentKeys.contains(k)) k],
  );
}

/// 결제 계좌 잔액 부족을 휴대폰(iOS·Android)과 Mac 알림으로 알린다. 앱이 켜져 있을 때 확인한다(서버 푸시 없음).
/// 처음 알릴 일이 생겼을 때 알림 권한을 묻고, 거절하면 묻지 않고 넘어간다(OS 가 다시 묻지 않는다).
class ShortfallNotifications {
  ShortfallNotifications._();

  static final instance = ShortfallNotifications._();

  static bool get supported => !kIsWeb && (Platform.isIOS || Platform.isAndroid || Platform.isMacOS);

  static const _prefsKey = 'shortfallAlertsNotified';
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _ready;
  bool _busy = false;
  (List<ShortfallAlert>, String)? _pending;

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

  Future<bool> _permitted() async {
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

  /// 지금 모자라는 대금 목록([current])에 맞춰 알림을 띄우고 거둔다. [channelName] 은 Android 설정에 보이는 알림 종류 이름.
  Future<void> sync(List<ShortfallAlert> current, {required String channelName, DateTime? now}) async {
    if (!supported) return;
    if (_busy) {
      _pending = (current, channelName); // 하던 것이 끝나면 가장 최근 목록으로 한 번 더 맞춘다.
      return;
    }
    _busy = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final notified = prefs.getStringList(_prefsKey) ?? const <String>[];
      final plan = planShortfallAlerts(current, notified, now ?? DateTime.now());
      if (plan.show.isEmpty && plan.cancel.isEmpty) return;
      await _init();
      for (final k in plan.cancel) {
        await _plugin.cancel(id: alertId(k));
      }
      final keep = [...plan.keep];
      if (plan.show.isNotEmpty && await _permitted()) {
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
      if (next != null) await sync(next.$1, channelName: next.$2);
    }
  }
}
