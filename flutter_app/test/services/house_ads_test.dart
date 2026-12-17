import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/l10n/tr.dart';
import 'package:money_book/services/house_ads.dart';

void main() {
  Map<String, dynamic> doc(List<Map<String, dynamic>> ads) => {'version': 1, 'ads': ads};
  Map<String, dynamic> ad(String id, {List<String>? platforms, String? until, Object? url, int? weight}) => {
        'id': id,
        'weight': ?weight,
        'platforms': ?platforms,
        'until': ?until,
        'text': {'ko': '한국어 $id', 'en': 'English $id'},
        'cta': {'ko': '보기', 'en': 'See'},
        'url': url ?? 'https://moneybookplus.com{prefix}/#download',
      };
  final now = DateTime(2026, 12, 17);

  test('형식이 틀리면 null', () {
    expect(HouseAds.parse('not json'), isNull);
    expect(HouseAds.parse('{"version":2,"ads":[]}'), isNull);
    expect(HouseAds.parse('{"version":1}'), isNull);
    expect(HouseAds.parse('{"version":1,"ads":[]}'), isNotNull);
  });

  test('언어: 그 언어 → 영어 → 한국어, 홈페이지 경로', () {
    final ko = HouseAds.pick(doc([ad('a')]), 'ko', platform: 'macos', now: now)!;
    expect(ko.text, '한국어 a');
    expect(ko.url.toString(), 'https://moneybookplus.com/#download');
    final vi = HouseAds.pick(doc([ad('a')]), 'vi', platform: 'macos', now: now)!;
    expect(vi.text, 'English a');
    expect(vi.url.toString(), 'https://moneybookplus.com/vi/#download');
  });

  test('플랫폼·기한·https 가 아니면 고르지 않는다', () {
    expect(HouseAds.pick(doc([ad('a', platforms: ['windows'])]), 'ko', platform: 'macos', now: now), isNull);
    expect(HouseAds.pick(doc([ad('a', until: '2026-12-16')]), 'ko', platform: 'macos', now: now), isNull);
    expect(HouseAds.pick(doc([ad('a', until: '2026-12-17')]), 'ko', platform: 'macos', now: now), isNotNull); // 그날까지는 보인다
    expect(HouseAds.pick(doc([ad('a', url: 'http://example.com')]), 'ko', platform: 'macos', now: now), isNull);
    expect(HouseAds.pick(doc([ad('a', url: 3)]), 'ko', platform: 'macos', now: now), isNull);
  });

  test('가중치대로 고른다', () {
    final d = doc([ad('a', weight: 1), ad('b', weight: 3)]);
    final r = Random(1);
    final counts = <String, int>{};
    for (var i = 0; i < 4000; i++) {
      final id = HouseAds.pick(d, 'ko', platform: 'windows', now: now, random: r)!.id;
      counts[id] = (counts[id] ?? 0) + 1;
    }
    expect(counts['b']! / counts['a']!, closeTo(3, 0.4));
  });

  test('앱에 든 기본 광고: 홈페이지 파일과 같고, 모든 앱 언어 문구가 있다', () {
    final asset = File('assets/house_ads.json').readAsStringSync();
    expect(asset, File('../website/src/ads/house.json').readAsStringSync());
    final d = HouseAds.parse(asset)!;
    for (final a in (d['ads'] as List).cast<Map<String, dynamic>>()) {
      for (final field in ['text', 'cta']) {
        expect((a[field] as Map).keys.toSet(), Tr.languages, reason: '${a['id']} $field');
      }
      for (final p in ['macos', 'windows']) {
        for (final lang in Tr.languages) {
          expect(HouseAd.from(a, lang, platform: p, now: now), isNotNull, reason: '${a['id']} $p $lang');
        }
      }
    }
    expect(jsonDecode(asset), isA<Map>());
  });
}
