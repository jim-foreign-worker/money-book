import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/data/providers.dart';

/// 첫 실행 기준 통화: 나라 → 언어 → USD.
void main() {
  test('나라를 알면 나라 통화', () {
    expect(currencyForLocale('KR', 'en'), 'KRW');
    expect(currencyForLocale('EC', 'es'), 'USD');
    expect(currencyForLocale('UY', 'es'), 'UYU');
    expect(currencyForLocale('PT', 'pt'), 'EUR');
    expect(currencyForLocale('CA', 'fr'), 'CAD');
  });

  test('나라를 모르면 언어, 그것도 모르면 USD', () {
    expect(currencyForLocale(null, 'ko'), 'KRW');
    expect(currencyForLocale(null, 'ru'), 'RUB');
    expect(currencyForLocale(null, 'es'), 'USD');
    expect(currencyForLocale('XX', 'de'), 'USD');
  });
}
