import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'analytics.dart' show appVersion;

/// 새 버전 안내. 홈페이지의 [feedUrl](website/src/app/version.json)을 읽어 이 앱의 버전과 견준다.
///
/// - 형식(version 1): {"version":1,"platforms":{"ios":{"latest":"1.0.3","minimum":"1.0.0","minimumFrom":"2027-01-10","url":"https://…"}}}
/// - 이 앱 < minimum → 강제 업데이트(닫을 수 없음). 이 앱 < latest → 안내(닫을 수 있음, 버전마다 한 번).
/// - minimumFrom(선택, YYYY-MM-DD): 기기 날짜로 이날부터 강제하고, 그전에는 닫을 수 있는 안내만 한다. 날짜를 잘못 적으면 강제하지 않는다.
/// - 플랫폼이 없으면 안내하지 않는다. latest 는 스토어에 실제로 나온 뒤에 올린다.
/// - minimum 이 latest 보다 크면(잘못 적음) 강제하지 않는다: 받을 수 없는 버전을 요구하며 앱을 막지 않게.
class AppUpdate {
  const AppUpdate({required this.latest, required this.url, required this.required});

  final String latest;
  final Uri url;
  final bool required;

  /// 시험할 때는 --dart-define=MB_UPDATE_FEED=… 로 바꾼다.
  static const feedUrl =
      String.fromEnvironment('MB_UPDATE_FEED', defaultValue: 'https://moneybookplus.com/app/version.json');
  static const _cacheKey = 'appUpdate:json';
  static const _dismissedKey = 'appUpdate:dismissed';

  static String? get platform => kIsWeb ? null : Platform.operatingSystem;

  /// 지금 보여 줄 안내. 읽지 못하면 지난번에 받은 내용을 쓴다(강제 업데이트를 비행기 모드로 피하지 못하게).
  static Future<AppUpdate?> check() async {
    final name = platform;
    if (name == null) return null;
    final prefs = await SharedPreferences.getInstance();
    var body = prefs.getString(_cacheKey);
    try {
      final res = await http.get(Uri.parse(feedUrl)).timeout(const Duration(seconds: 6));
      final text = utf8.decode(res.bodyBytes);
      if (res.statusCode == 200 && _platforms(text) != null) {
        body = text;
        await prefs.setString(_cacheKey, text);
      }
    } catch (_) {
      // 오프라인 등: 지난번 내용으로.
    }
    if (body == null) return null;
    return evaluate(body, platform: name, current: appVersion, dismissed: prefs.getString(_dismissedKey));
  }

  /// 「나중에」: 이 버전은 다시 안내하지 않는다.
  static Future<void> dismiss(String version) async =>
      (await SharedPreferences.getInstance()).setString(_dismissedKey, version);

  static AppUpdate? evaluate(String body, {required String platform, required String current, String? dismissed, DateTime? now}) {
    final entry = _platforms(body)?[platform];
    if (entry is! Map) return null;
    final latest = entry['latest'], minimum = entry['minimum'], url = Uri.tryParse('${entry['url']}');
    final l = _parts(latest), c = _parts(current), m = _parts(minimum);
    if (l == null || c == null || url == null || url.scheme != 'https' || _compare(c, l) >= 0) return null;
    final required =
        m != null && _compare(c, m) < 0 && _compare(m, l) <= 0 && _started(entry['minimumFrom'], now ?? DateTime.now());
    // Mac 앱은 스스로 새 버전을 알린다(Sparkle). 겹치지 않게 강제할 때만 보인다.
    if (!required && (dismissed == latest || platform == 'macos')) return null;
    return AppUpdate(latest: latest as String, url: url, required: required);
  }

  static Map<String, dynamic>? _platforms(String body) {
    try {
      final doc = jsonDecode(body);
      return doc is Map && doc['version'] == 1 && doc['platforms'] is Map<String, dynamic>
          ? doc['platforms'] as Map<String, dynamic>
          : null;
    } catch (_) {
      return null;
    }
  }

  /// 강제를 시작할 날이 되었는가. 날짜가 없으면 바로.
  static bool _started(Object? from, DateTime now) {
    if (from == null) return true;
    if (from is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(from)) return false;
    final day = DateTime.tryParse(from);
    // 2027-02-30 처럼 없는 날짜는 다음 달로 넘어가므로 다시 적어 견준다.
    return day != null && day.toIso8601String().startsWith(from) && !now.isBefore(day);
  }

  /// "1.0.3" → [1, 0, 3]. 형식이 다르면 null.
  static List<int>? _parts(Object? version) {
    if (version is! String || !RegExp(r'^\d+(\.\d+){0,3}$').hasMatch(version)) return null;
    final parts = version.split('.').map(int.parse).toList();
    return [...parts, for (var i = parts.length; i < 4; i++) 0];
  }

  static int _compare(List<int> a, List<int> b) {
    for (var i = 0; i < 4; i++) {
      if (a[i] != b[i]) return a[i].compareTo(b[i]);
    }
    return 0;
  }
}
