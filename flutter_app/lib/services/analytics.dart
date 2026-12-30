import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier, debugPrint, kIsWeb;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

/// pubspec.yaml 의 version(빌드 번호 앞). 테스트가 둘이 같은지 본다.
const appVersion = '1.0.5';

/// 사용 통계(자체 수집, supabase/migrations/20261212000002_analytics.sql).
///
/// - 사람과 잇지 않는다: 계정 id·이메일 없이 이 기기에서 만든 무작위 id 만 보낸다. 광고 id 는 쓰지 않는다.
/// - 값은 보내지 않는다: 금액·메모·분류·계좌 이름 없이 "언제 무엇을 했는지"와 짧은 구분값(입력 경로 등)만.
/// - 자녀 계정, 설정에서 '사용 통계 보내기'를 끈 기기는 보내지 않는다(모아 둔 것도 버린다).
/// - 동의가 필요한 곳([configure] 의 consentNeeded)에서는 동의하기 전까지 모으지도 보내지도 않는다. 이미 쓰던 기기도 같다.
/// - 서버에 못 보내면 기기에 모아 두었다가(최대 [_maxQueue]개) 다음에 보낸다.
class Analytics {
  Analytics._();
  static final Analytics instance = Analytics._();

  static const offKey = 'analytics.off';
  /// 보내도 되는지 직접 답한 것(카드 또는 설정). 없으면 아직 답하지 않았다.
  static const _consentKey = 'analytics.consent';
  static const _deviceKey = 'analytics.device';
  static const _queueKey = 'analytics.queue';
  static const _lastOpenKey = 'analytics.lastOpen';
  static const _featurePrefix = 'analytics.feature.';
  /// '어떻게 알게 되셨나요?' 카드: wait(새로 설치, 첫 거래 전) → ask(보여 줌) → done. 이 버전 전에 설치한 기기에는 없다(묻지 않는다).
  static const _heardKey = 'analytics.heard';
  static const _maxQueue = 200;
  static const _batch = 50;

  SharedPreferences? _prefs;
  Future<int> Function(List<Map<String, Object?>> events)? _send;
  String _platform = '';
  bool _child = false;
  bool _flushing = false;
  bool _held = false;
  bool Function()? _consentNeeded;
  Timer? _timer;

  final _askHeardFrom = ValueNotifier(false);

  /// '어떻게 알게 되셨나요?'를 물을 때인지(HeardFromCard).
  ValueListenable<bool> get askHeardFrom => _askHeardFrom;

  final _askConsent = ValueNotifier(false);

  /// 사용 통계를 보내도 되는지 물을 때인지(AnalyticsConsentCard).
  ValueListenable<bool> get askConsent => _askConsent;

  /// 지금 화면 언어(MoneyBookApp 이 맞춘다).
  String lang = '';

  /// 로그인 화면에서 고른 방법(email·apple·google). 로그인이 끝났을 때 login_done 에 붙인다.
  String? loginMethod;

  /// main() 이 부른다. send 가 없으면(서버 없는 빌드) 아무것도 하지 않는다.
  /// consentNeeded 는 쓸 때마다 부른다: 앱을 켜 둔 채 유럽으로 가도 그때부터 동의를 받는다.
  void configure({
    required SharedPreferences prefs,
    Future<int> Function(List<Map<String, Object?>>)? send,
    String? platform,
    bool Function()? consentNeeded,
  }) {
    _prefs = prefs;
    _send = send;
    _platform = platform ?? _currentPlatform();
    _consentNeeded = consentNeeded;
    _refreshAsk();
  }

  /// 테스트용: 처음 상태로.
  void resetForTest() {
    _prefs = null;
    _send = null;
    _child = false;
    _flushing = false;
    _held = false;
    _consentNeeded = null;
    _timer?.cancel();
    _timer = null;
    loginMethod = null;
    lang = '';
    _askHeardFrom.value = false;
    _askConsent.value = false;
  }

  bool get _enabled => _prefs != null && _send != null && !_child && !off;

  bool get _needsConsent => _consentNeeded?.call() ?? false;

  /// 동의가 필요한데 아직 답하지 않았다. 전에 설정에서 꺼 둔 기기는 이미 거절한 것으로 보고 묻지 않는다.
  bool get undecided => _prefs != null && _send != null && _needsConsent && _prefs!.getBool(offKey) != true && _prefs!.getBool(_consentKey) == null;

  /// 보내지 않는 상태: 설정의 '사용 통계 보내기'를 껐거나, 동의가 필요한 곳에서 동의하지 않았다.
  bool get off => (_prefs?.getBool(offKey) ?? false) || (_needsConsent && _prefs?.getBool(_consentKey) != true);

  Future<void> setOff(bool value) async {
    final prefs = _prefs;
    if (prefs == null) return;
    await prefs.setBool(offKey, value);
    await prefs.setBool(_consentKey, !value);
    if (value) await prefs.remove(_queueKey);
    if (value && _needsConsent) await prefs.remove(_deviceKey); // 동의하지 않은 기기에 구분 번호를 남겨 두지 않는다
    _refreshAsk();
  }

  void _refreshAsk() {
    _askHeardFrom.value = _enabled && _prefs!.getString(_heardKey) == 'ask';
    _askConsent.value = undecided;
    // 이 버전 전에 모아 둔 것도 동의 전에는 두지 않는다.
    if (undecided && _prefs!.containsKey(_queueKey)) unawaited(_prefs!.remove(_queueKey));
  }

  /// 자녀 계정이면 보내지 않고, 모아 둔 것도 버린다(HomeShell 이 역할을 보고 맞춘다).
  set child(bool value) {
    if (value == _child) return;
    _child = value;
    if (value) unawaited(_prefs?.remove(_queueKey));
  }

  /// 로그인 중에는 모으기만 하고 보내지 않는다: 자녀 계정인지 아직 모른다.
  /// 자녀로 밝혀지면 [child] 가 모아 둔 것을 버리고, 아니면 [release] 가 보낸다.
  void hold() => _held = true;

  /// 역할(자녀인지)을 알았다(HomeShell), 또는 로그인하지 않고 로그인 화면을 닫았다.
  void release() {
    if (!_held) return;
    _held = false;
    unawaited(flush());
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
      'tz': DateTime.now().timeZoneOffset.inMinutes, // 재방문을 현지 날짜로 센다
      'eid': const Uuid().v4(), // 보낸 줄만 골라 지우려고(서버는 쓰지 않는다)
    }));
    if (queue.length > _maxQueue) queue.removeRange(0, queue.length - _maxQueue);
    unawaited(prefs.setStringList(_queueKey, queue));
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 2), () => unawaited(flush()));
  }

  /// 이 기기에서 처음 한 번만(첫 실행·첫 화면 등).
  void trackOnce(String name, [Map<String, String> props = const {}]) {
    final prefs = _prefs;
    // 동의를 기다리는 동안에는 '이미 지났음'도 남기지 않는다: 동의하면 그때부터 센다.
    if (prefs == null || _send == null || undecided) return;
    final key = 'analytics.once.$name';
    if (prefs.getBool(key) == true) return;
    // 꺼 둔 동안에도 '이미 지났음'으로 표시한다: 나중에 켰을 때 첫 실행으로 다시 세지 않게.
    unawaited(prefs.setBool(key, true));
    track(name, props);
  }

  /// 첫 실행. 새로 설치한 기기에서 처음 부른 것이면 true.
  bool firstOpened() {
    final prefs = _prefs;
    if (prefs == null || _send == null || undecided || prefs.getBool('analytics.once.first_open') == true) return false;
    unawaited(prefs.setString(_heardKey, 'wait'));
    trackOnce('first_open');
    return true;
  }

  /// 새 거래를 저장했다. 새로 설치한 기기의 첫 거래면 어떻게 알게 됐는지 물을 때가 된다.
  void transactionAdded(String source) {
    track('transaction_added', {'source': source});
    if (!_enabled || _prefs!.getString(_heardKey) != 'wait') return;
    unawaited(_prefs!.setString(_heardKey, 'ask'));
    _askHeardFrom.value = true;
  }

  /// 카드의 답(friend·search·store·community·social·other) 또는 닫기(skip). 한 번만 보낸다.
  void answerHeardFrom(String answer) {
    if (!_askHeardFrom.value) return;
    unawaited(_prefs?.setString(_heardKey, 'done'));
    _askHeardFrom.value = false;
    track('heard_from', {'answer': answer});
  }

  /// 기능을 쓴 날 하루 한 번: budget·statistics·recurring·reconcile·export·rates·contact.
  void featureUsed(String feature) {
    if (!_enabled) return;
    final key = '$_featurePrefix$feature';
    if (_prefs!.getString(key) == _today) return;
    unawaited(_prefs!.setString(key, _today));
    track('feature_used', {'feature': feature});
  }

  static String get _today {
    final now = DateTime.now();
    return '${now.year}-${now.month}-${now.day}';
  }

  /// 앱을 연 날 하루 한 번(재방문율). 기기 날짜 기준.
  void appOpened() {
    final prefs = _prefs;
    if (prefs == null) return;
    _refreshAsk(); // 앱을 켜 둔 사이 시간대가 바뀌었을 수 있다
    if (!_enabled) return;
    final today = _today;
    if (prefs.getString(_lastOpenKey) == today) return;
    unawaited(prefs.setString(_lastOpenKey, today));
    track('app_open');
    unawaited(flush());
  }

  /// 모아 둔 것을 보낸다. 실패하면 그대로 두었다가 다음에.
  Future<void> flush() async {
    if (!_enabled || _flushing || _held) return;
    _flushing = true;
    try {
      final prefs = _prefs!;
      while (true) {
        final queue = prefs.getStringList(_queueKey) ?? const <String>[];
        if (queue.isEmpty) return;
        final batch = queue.take(_batch).toList();
        await _send!([for (final e in batch) (jsonDecode(e) as Map).cast<String, Object?>()]);
        // 보낸 줄만 지운다. 보내는 동안 새로 쌓이거나 200개를 넘어 앞이 잘려도 엉뚱한 줄을 지우지 않는다.
        final sent = batch.toSet();
        final now = prefs.getStringList(_queueKey) ?? const <String>[];
        await prefs.setStringList(_queueKey, [for (final e in now) if (!sent.contains(e)) e]);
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
