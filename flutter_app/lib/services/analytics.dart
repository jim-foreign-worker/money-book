import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

/// pubspec.yaml 의 version(빌드 번호 앞). 테스트가 둘이 같은지 본다.
const appVersion = '1.0.0';

/// 사용 통계(자체 수집, supabase/migrations/20261212000002_analytics.sql).
///
/// - 사람과 잇지 않는다: 계정 id·이메일 없이 이 기기에서 만든 무작위 id 만 보낸다. 광고 id 는 쓰지 않는다.
/// - 값은 보내지 않는다: 금액·메모·분류·계좌 이름 없이 "언제 무엇을 했는지"와 짧은 구분값(입력 경로 등)만.
/// - 자녀 계정, 설정에서 '사용 통계 보내기'를 끈 기기는 보내지 않는다(모아 둔 것도 버린다).
/// - 서버에 못 보내면 기기에 모아 두었다가(최대 [_maxQueue]개) 다음에 보낸다.
class Analytics {
  Analytics._();
  static final Analytics instance = Analytics._();

  static const offKey = 'analytics.off';
  static const _deviceKey = 'analytics.device';
  static const _queueKey = 'analytics.queue';
  static const _lastOpenKey = 'analytics.lastOpen';
  static const _maxQueue = 200;
  static const _batch = 50;

  SharedPreferences? _prefs;
  Future<int> Function(List<Map<String, Object?>> events)? _send;
  String _platform = '';
  bool _child = false;
  bool _flushing = false;
  Timer? _timer;

  /// 지금 화면 언어(MoneyBookApp 이 맞춘다).
  String lang = '';

  /// 로그인 화면에서 고른 방법(email·apple·google). 로그인이 끝났을 때 login_done 에 붙인다.
  String? loginMethod;

  /// main() 이 부른다. send 가 없으면(서버 없는 빌드) 아무것도 하지 않는다.
  void configure({required SharedPreferences prefs, Future<int> Function(List<Map<String, Object?>>)? send, String? platform}) {
    _prefs = prefs;
    _send = send;
    _platform = platform ?? _currentPlatform();
  }

  /// 테스트용: 처음 상태로.
  void resetForTest() {
    _prefs = null;
    _send = null;
    _child = false;
    _flushing = false;
    _timer?.cancel();
    _timer = null;
    loginMethod = null;
    lang = '';
  }

  bool get _enabled => _prefs != null && _send != null && !_child && !off;

  /// 설정의 '사용 통계 보내기'를 끈 상태.
  bool get off => _prefs?.getBool(offKey) ?? false;

  Future<void> setOff(bool value) async {
    final prefs = _prefs;
    if (prefs == null) return;
    await prefs.setBool(offKey, value);
    if (value) await prefs.remove(_queueKey);
  }

  /// 자녀 계정이면 보내지 않고, 모아 둔 것도 버린다(HomeShell 이 역할을 보고 맞춘다).
  set child(bool value) {
    if (value == _child) return;
    _child = value;
    if (value) unawaited(_prefs?.remove(_queueKey));
  }

  String get _device {
    final prefs = _prefs!;
    var id = prefs.getString(_deviceKey);
    if (id == null) {
      id = const Uuid().v4();
      unawaited(prefs.setString(_deviceKey, id));
    }
    return id;
  }

  /// 이벤트 하나를 모아 두고 곧 보낸다. props 에는 짧은 구분값만(서버가 300자 넘으면 버린다).
  void track(String name, [Map<String, String> props = const {}]) {
    if (!_enabled) return;
    final prefs = _prefs!;
    final queue = prefs.getStringList(_queueKey) ?? <String>[];
    queue.add(jsonEncode({
      'device_id': _device,
      'name': name,
      'props': props,
      'platform': _platform,
      'lang': lang,
      'app_version': appVersion,
      'at': DateTime.now().toUtc().toIso8601String(),
    }));
    if (queue.length > _maxQueue) queue.removeRange(0, queue.length - _maxQueue);
    unawaited(prefs.setStringList(_queueKey, queue));
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 2), () => unawaited(flush()));
  }

  /// 이 기기에서 처음 한 번만(첫 실행·첫 화면 등).
  void trackOnce(String name, [Map<String, String> props = const {}]) {
    final prefs = _prefs;
    if (prefs == null || !_enabled) return;
    final key = 'analytics.once.$name';
    if (prefs.getBool(key) == true) return;
    unawaited(prefs.setBool(key, true));
    track(name, props);
  }

  /// 앱을 연 날 하루 한 번(재방문율). 기기 날짜 기준.
  void appOpened() {
    final prefs = _prefs;
    if (prefs == null || !_enabled) return;
    final now = DateTime.now();
    final today = '${now.year}-${now.month}-${now.day}';
    if (prefs.getString(_lastOpenKey) == today) return;
    unawaited(prefs.setString(_lastOpenKey, today));
    track('app_open');
    unawaited(flush());
  }

  /// 모아 둔 것을 보낸다. 실패하면 그대로 두었다가 다음에.
  Future<void> flush() async {
    if (!_enabled || _flushing) return;
    _flushing = true;
    try {
      final prefs = _prefs!;
      while (true) {
        final queue = prefs.getStringList(_queueKey) ?? const <String>[];
        if (queue.isEmpty) return;
        final batch = queue.take(_batch).toList();
        await _send!([for (final e in batch) (jsonDecode(e) as Map).cast<String, Object?>()]);
        // 보내는 동안 새로 쌓인 것은 남긴다.
        final now = prefs.getStringList(_queueKey) ?? const <String>[];
        await prefs.setStringList(_queueKey, now.length >= batch.length ? now.sublist(batch.length) : const []);
      }
    } catch (e) {
      debugPrint('analytics flush failed ${e.runtimeType}');
    } finally {
      _flushing = false;
    }
  }

  static String _currentPlatform() {
    if (kIsWeb) return 'web';
    if (Platform.isIOS) return 'ios';
    if (Platform.isAndroid) return 'android';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isWindows) return 'windows';
    return 'other';
  }
}
