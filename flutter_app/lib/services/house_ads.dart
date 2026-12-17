import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// PC 앱(Mac·Windows)의 자체 광고 칸. AdMob 은 휴대폰용만 있어서 PC 에는 우리가 정한 광고(지금은 앱 홍보)를 보인다.
///
/// - 내용은 홈페이지의 [feedUrl](website/src/ads/house.json)에서 읽는다 → 앱을 다시 내지 않고 바꿀 수 있다.
/// - 읽지 못하면 마지막으로 받은 내용, 그것도 없으면 앱에 들어 있는 assets/house_ads.json 을 쓴다.
/// - 형식(version 1):
///   {"version":1,"ads":[{"id":"mobile","weight":1,"platforms":["macos","windows"],"until":"2027-06-30",
///     "text":{"ko":"…","en":"…"},"cta":{"ko":"…","en":"…"},"url":"https://moneybookplus.com{prefix}/#download"}]}
///   text·cta 는 언어별(없으면 영어, 그것도 없으면 한국어). url 의 {prefix} 는 홈페이지 언어 경로(한국어 '', 그 밖 '/en' 등).
///   until(선택)이 지나면 보이지 않는다. url 은 https 만.
class HouseAds {
  HouseAds._();

  static const feedUrl = 'https://moneybookplus.com/ads/house.json';
  static const _cacheKey = 'houseAds:json';

  static bool get platformSupported => !kIsWeb && (Platform.isMacOS || Platform.isWindows);

  static String get _platform => Platform.isMacOS ? 'macos' : 'windows';

  /// 쓸 광고 목록(원본 JSON). 홈페이지 → 지난번 받은 것 → 앱에 들어 있는 것 순서.
  static Future<Map<String, dynamic>> load() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final res = await http.get(Uri.parse(feedUrl)).timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final body = utf8.decode(res.bodyBytes);
        final doc = parse(body);
        if (doc != null) {
          await prefs.setString(_cacheKey, body);
          return doc;
        }
      }
    } catch (_) {
      // 오프라인 등: 아래로.
    }
    final cached = prefs.getString(_cacheKey);
    final fromCache = cached == null ? null : parse(cached);
    if (fromCache != null) return fromCache;
    return parse(await rootBundle.loadString('assets/house_ads.json')) ?? const {'version': 1, 'ads': []};
  }

  /// 형식이 맞으면 문서, 아니면 null.
  static Map<String, dynamic>? parse(String body) {
    try {
      final doc = jsonDecode(body);
      if (doc is! Map<String, dynamic> || doc['version'] != 1 || doc['ads'] is! List) return null;
      return doc;
    } catch (_) {
      return null;
    }
  }

  /// 이 플랫폼·언어·날짜에 보일 광고 하나(가중치 무작위). 없으면 null.
  static HouseAd? pick(Map<String, dynamic> doc, String languageCode, {String? platform, DateTime? now, Random? random}) {
    final all = (doc['ads'] as List).whereType<Map<String, dynamic>>();
    final candidates = [
      for (final a in all)
        ?HouseAd.from(a, languageCode, platform: platform ?? _platform, now: now ?? DateTime.now()),
    ];
    if (candidates.isEmpty) return null;
    final total = candidates.fold<int>(0, (s, a) => s + a.weight);
    var r = (random ?? Random()).nextInt(total);
    for (final a in candidates) {
      if (r < a.weight) return a;
      r -= a.weight;
    }
    return candidates.last;
  }
}

class HouseAd {
  const HouseAd({required this.id, required this.text, required this.cta, required this.url, this.weight = 1});

  final String id;
  final String text;
  final String cta;
  final Uri url;
  final int weight;

  /// 홈페이지 언어 경로. 한국어는 맨 앞('/'), 그 밖 언어는 '/en/' 처럼(website/build.py path_for).
  @visibleForTesting
  static String prefixFor(String languageCode) => languageCode == 'ko' ? '' : '/$languageCode';

  /// 조건에 맞지 않거나 형식이 틀리면 null.
  static HouseAd? from(Map<String, dynamic> a, String languageCode, {required String platform, required DateTime now}) {
    final platforms = a['platforms'];
    if (platforms is List && !platforms.contains(platform)) return null;
    final until = a['until'];
    if (until is String) {
      final end = DateTime.tryParse(until);
      if (end != null && !now.isBefore(end.add(const Duration(days: 1)))) return null;
    }
    String? pickLang(Object? m) {
      if (m is! Map) return null;
      final v = m[languageCode] ?? m['en'] ?? m['ko'];
      return v is String && v.trim().isNotEmpty ? v.trim() : null;
    }

    final text = pickLang(a['text']);
    final cta = pickLang(a['cta']);
    final rawUrl = a['url'];
    if (text == null || cta == null || rawUrl is! String) return null;
    final url = Uri.tryParse(rawUrl.replaceAll('{prefix}', prefixFor(languageCode)));
    if (url == null || url.scheme != 'https') return null;
    final weight = a['weight'];
    return HouseAd(
      id: '${a['id'] ?? ''}',
      text: text,
      cta: cta,
      url: url,
      weight: weight is int && weight > 0 ? weight : 1,
    );
  }
}
