import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/services/legal_links.dart';

void main() {
  test('한국어는 회사 홈페이지의 한국어판', () {
    expect('${legalUrl('ko', LegalPage.privacy)}', 'https://studio417.com/ko/moneybook/privacy/');
    expect('${legalUrl('ko', LegalPage.terms)}', 'https://studio417.com/ko/moneybook/terms/');
  });

  test('베트남어는 번역본이 있는 moneybookplus.com', () {
    expect('${legalUrl('vi', LegalPage.privacy)}', 'https://moneybookplus.com/vi/privacy/');
    expect('${legalUrl('vi', LegalPage.terms)}', 'https://moneybookplus.com/vi/terms/');
  });

  test('나머지 앱 언어는 모두 영어판', () {
    final strings = jsonDecode(File('assets/i18n/strings.json').readAsStringSync()) as Map<String, dynamic>;
    final languages = (strings['이용약관'] as Map<String, dynamic>).keys.toSet().difference({'ko', 'vi'});
    expect(languages, containsAll(['en', 'ja', 'zh']));
    for (final lang in languages) {
      expect('${legalUrl(lang, LegalPage.privacy)}', 'https://studio417.com/moneybook/privacy/', reason: lang);
      expect('${legalUrl(lang, LegalPage.terms)}', 'https://studio417.com/moneybook/terms/', reason: lang);
    }
  });
}
