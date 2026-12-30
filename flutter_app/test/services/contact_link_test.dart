import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/services/contact_link.dart';

void main() {
  test('한국어는 한국어판, 나머지 앱 언어는 영어판에 언어를 붙인다', () {
    expect('${contactUrl('ko', platform: 'ios', version: '1.0.5')}',
        'https://studio417.com/ko/contact/?app=moneybook&platform=ios&v=1.0.5&lang=ko');
    final strings = jsonDecode(File('assets/i18n/strings.json').readAsStringSync()) as Map<String, dynamic>;
    for (final lang in (strings['문의하기'] as Map<String, dynamic>).keys) {
      expect('${contactUrl(lang, platform: 'android', version: '1.0.5')}',
          'https://studio417.com/contact/?app=moneybook&platform=android&v=1.0.5&lang=$lang');
    }
  });

  test('네 가지 값 말고는 아무것도 붙지 않는다', () {
    for (final platform in ['ios', 'android', 'macos', 'windows']) {
      final url = contactUrl('vi', platform: platform);
      expect(url.queryParametersAll.keys.toSet(), {'app', 'platform', 'v', 'lang'});
      expect(url.queryParametersAll.values.every((v) => v.length == 1), isTrue);
      expect(url.hasFragment, isFalse);
      expect(url.userInfo, isEmpty);
    }
  });
}
