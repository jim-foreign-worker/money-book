import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/core/currency_code.dart';
import 'package:money_book/core/local_day.dart';
import 'package:money_book/core/rates/exchange_rate_provider.dart';
import 'package:money_book/core/rates/exchange_rate_table.dart';
import 'package:money_book/data/models.dart';
import 'package:money_book/services/rate_sync.dart';

import 'feature_test_helpers.dart';

class _FakeProvider extends ExchangeRateProvider {
  _FakeProvider(this.name, this.supportedCurrencies, {this.fail = false});

  @override
  final String name;
  @override
  final Set<CurrencyCode>? supportedCurrencies;
  final bool fail;
  final calls = <(LocalDay, LocalDay, List<CurrencyCode>)>[];

  @override
  CurrencyCode get baseCurrency => CurrencyCode.eur;

  @override
  Future<List<ExchangeRate>> fetchRates({required LocalDay from, required LocalDay to, required List<CurrencyCode> symbols}) async {
    calls.add((from, to, symbols));
    if (fail) throw ExchangeRateProviderError.unreadable;
    return [
      for (var day = from; day <= to; day = day.addingDays(1))
        for (final s in symbols) ExchangeRate(day: day, base: CurrencyCode.eur, quote: s, rate: d('1000')),
    ];
  }
}

void main() {
  late TestLedger ledger;
  final today = LocalDay.of(2026, 12, 6)!;

  setUp(() async => ledger = await TestLedger.open());
  tearDown(() => ledger.close());

  test('빠진 구간만 받고, 지원하지 않는 통화는 알려 준다', () async {
    await ledger.repo.saveAccount(name: 'USD', kind: AccountKind.bank, currency: CurrencyCode.usd, openingBalance: d('0'));
    await ledger.repo.saveAccount(name: 'XYZ', kind: AccountKind.bank, currency: CurrencyCode.tryParse('XYZ')!, openingBalance: d('0'));
    final ecb = _FakeProvider('ecb', {CurrencyCode.krw, CurrencyCode.usd});

    final first = await syncRates(ledger.repo, providers: [ecb], today: today);
    // 거래가 없으면 오늘 − 7일 ~ 오늘, KRW·USD 각 8일.
    expect(first.inserted, 16);
    expect(first.unsupported, [CurrencyCode.tryParse('XYZ')]);
    expect(ecb.calls.single.$1, today.addingDays(-7));

    final again = await syncRates(ledger.repo, providers: [ecb], today: today);
    expect(again.inserted, 0);
    expect(ecb.calls.length, 1); // 이미 받은 구간은 요청하지 않는다

    final next = await syncRates(ledger.repo, providers: [ecb], today: today.addingDays(1));
    expect(next.inserted, 2);
    expect(ecb.calls.last.$1, today.addingDays(1));
  });

  test('한 출처가 실패해도 다른 출처 환율은 저장하고, 모두 실패하면 오류', () async {
    await ledger.repo.saveAccount(name: 'VND', kind: AccountKind.bank, currency: CurrencyCode.vnd, openingBalance: d('0'));
    final broken = _FakeProvider('ecb', {CurrencyCode.krw}, fail: true);
    final other = _FakeProvider('api', null);
    final result = await syncRates(ledger.repo, providers: [broken, other], today: today);
    expect(result.inserted, 8); // VND 8일
    expect(result.unsupported, isEmpty);

    final ledger2 = await TestLedger.open();
    addTearDown(ledger2.close);
    await expectLater(
      syncRates(ledger2.repo, providers: [_FakeProvider('ecb', null, fail: true)], today: today),
      throwsA(isA<ExchangeRateProviderError>()),
    );
  });
}
