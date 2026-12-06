// Swift ExchangeRateTests.swift 를 옮긴 것.
import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:money_book/core/currency_code.dart';
import 'package:money_book/core/local_day.dart';
import 'package:money_book/core/rates/exchange_rate_provider.dart';
import 'package:money_book/core/rates/exchange_rate_table.dart';

LocalDay day(String iso) => LocalDay.tryParseIso(iso)!;
Decimal dec(String s) => Decimal.parse(s);

const eur = CurrencyCode.eur, usd = CurrencyCode.usd, krw = CurrencyCode.krw, vnd = CurrencyCode.vnd;

/// 2024-01-05(금), 2024-01-08(월) ECB 고시를 흉내 낸 표. 주말은 고시가 없다.
ExchangeRateTable ecbTable() => ExchangeRateTable(rates: [
      ExchangeRate(day: day('2024-01-05'), base: eur, quote: usd, rate: dec('1.0921')),
      ExchangeRate(day: day('2024-01-05'), base: eur, quote: krw, rate: dec('1437.53')),
      ExchangeRate(day: day('2024-01-08'), base: eur, quote: usd, rate: dec('1.0946')),
      ExchangeRate(day: day('2024-01-08'), base: eur, quote: krw, rate: dec('1441.10')),
    ]);

void main() {
  group('ExchangeRateTable', () {
    test('sameCurrencyIsIdentity', () {
      final applied = ecbTable().rate(from: krw, to: krw, on: day('2024-01-06'))!;
      expect(applied.rate, Decimal.one);
      expect(applied.publishedDay, isNull);
    });

    test('directRateOnPublishedDay', () {
      final applied = ecbTable().rate(from: eur, to: krw, on: day('2024-01-08'))!;
      expect(applied.rate, dec('1441.10'));
      expect(applied.publishedDay, day('2024-01-08'));
      expect(applied.isCross, isFalse);
    });

    test('weekendFallsBackToPreviousBusinessDay', () {
      final table = ecbTable();
      expect(table.rate(from: eur, to: krw, on: day('2024-01-06'))?.publishedDay, day('2024-01-05'));
      expect(table.rate(from: eur, to: krw, on: day('2024-01-07'))?.rate, dec('1437.53'));
    });

    test('noRateBeforeFirstPublication', () {
      expect(ecbTable().rate(from: eur, to: krw, on: day('2024-01-04')), isNull);
    });

    test('lookbackLimit', () {
      final table = ecbTable();
      expect(table.rate(from: eur, to: krw, on: day('2024-01-22')), isNotNull); // 14일
      expect(table.rate(from: eur, to: krw, on: day('2024-01-23')), isNull); // 15일
    });

    test('inverseRate', () {
      final applied = ecbTable().rate(from: krw, to: eur, on: day('2024-01-08'))!;
      expect(applied.rate, decimalDivide(Decimal.one, dec('1441.10')));
    });

    test('crossRateViaEUR', () {
      final applied = ecbTable().rate(from: usd, to: krw, on: day('2024-01-08'))!;
      expect(applied.path, [usd, eur, krw]);
      expect(applied.publishedDay, day('2024-01-08'));
      // 1441.10 / 1.0946 = 1316.5539...
      expect(applied.rate.round(scale: 4), dec('1316.5540'));
    });

    test('crossUsesOlderOfTwoPublishedDays', () {
      final table = ecbTable();
      table.insert(ExchangeRate(day: day('2024-01-09'), base: eur, quote: krw, rate: dec('1450')));
      final applied = table.rate(from: usd, to: krw, on: day('2024-01-09'))!;
      expect(applied.publishedDay, day('2024-01-08'));
      expect(applied.rate, decimalDivide(Decimal.one, dec('1.0946')) * dec('1450'));
    });

    test('manualRateWinsOnSameDay', () {
      final table = ecbTable();
      table.insert(ExchangeRate(
          day: day('2024-01-08'), base: eur, quote: krw, rate: dec('1500'), source: RateSource.manual));
      final applied = table.rate(from: eur, to: krw, on: day('2024-01-08'))!;
      expect(applied.rate, dec('1500'));
      expect(applied.isManual, isTrue);
    });

    test('newerProviderRateBeatsOlderManualRate', () {
      final table = ecbTable();
      table.insert(ExchangeRate(
          day: day('2024-01-05'), base: eur, quote: krw, rate: dec('1500'), source: RateSource.manual));
      expect(table.rate(from: eur, to: krw, on: day('2024-01-08'))?.rate, dec('1441.10'));
      expect(table.rate(from: eur, to: krw, on: day('2024-01-06'))?.rate, dec('1500'));
    });

    test('manualDirectRateForUnsupportedCurrency', () {
      // ECB가 고시하지 않는 VND: KRW→VND를 직접 입력하면 VND→USD 같은 교차도 계산된다.
      final table = ecbTable();
      table.insert(ExchangeRate(
          day: day('2024-01-08'), base: krw, quote: vnd, rate: dec('18.5'), source: RateSource.manual));
      expect(table.rate(from: vnd, to: krw, on: day('2024-01-10'))?.rate, decimalDivide(Decimal.one, dec('18.5')));
      expect(table.rate(from: vnd, to: eur, on: day('2024-01-08')), isNull); // KRW는 피벗이 아님
      table.pivots = [eur, usd, krw];
      expect(table.rate(from: vnd, to: eur, on: day('2024-01-08')), isNotNull);
    });

    test('insertOverwritesSameDaySameSource', () {
      final table = ecbTable();
      table.insert(ExchangeRate(day: day('2024-01-08'), base: eur, quote: krw, rate: dec('1442')));
      expect(table.rate(from: eur, to: krw, on: day('2024-01-08'))?.rate, dec('1442'));
    });
  });

  group('Frankfurter', () {
    test('parsesRangeResponse', () {
      const json = '''
{"amount":1.0,"base":"EUR","start_date":"2024-01-05","end_date":"2024-01-08",
 "rates":{"2024-01-05":{"KRW":1437.53,"USD":1.0921},"2024-01-08":{"KRW":1441.1,"USD":1.0946}}}
''';
      final rates = FrankfurterProvider.parse(utf8.encode(json));
      expect(rates.length, 4);
      expect(rates.first, ExchangeRate(day: day('2024-01-05'), base: eur, quote: krw, rate: dec('1437.53')));
      expect(rates.last.rate, dec('1.0946'));
    });

    test('requestURL', () {
      final url = FrankfurterProvider().requestURL(from: day('2024-01-01'), to: day('2024-01-31'), symbols: [usd, krw]);
      expect(url.toString(), 'https://api.frankfurter.dev/v1/2024-01-01..2024-01-31?from=EUR&to=KRW,USD');
    });

    test('rejectsGarbage', () {
      expect(() => FrankfurterProvider.parse(utf8.encode('{"message":"not found"}')),
          throwsA(ExchangeRateProviderError.unreadable));
    });

    // Swift 에는 없는 네트워크 경로 확인(MockClient).
    test('fetchRates 는 주입한 클라이언트를 쓴다', () async {
      final client = MockClient((request) async {
        expect(request.url.toString(), 'https://api.frankfurter.dev/v1/2024-01-05..2024-01-08?from=EUR&to=KRW');
        return http.Response('{"base":"EUR","rates":{"2024-01-05":{"KRW":1437.53}}}', 200);
      });
      final rates = await FrankfurterProvider(client: client)
          .fetchRates(from: day('2024-01-05'), to: day('2024-01-08'), symbols: [krw, eur, vnd]);
      expect(rates, [ExchangeRate(day: day('2024-01-05'), base: eur, quote: krw, rate: dec('1437.53'))]);
    });

    test('fetchRates 는 200 이 아니면 badStatus', () async {
      final client = MockClient((_) async => http.Response('nope', 503));
      await expectLater(
          FrankfurterProvider(client: client).fetchRates(from: day('2024-01-05'), to: day('2024-01-08'), symbols: [krw]),
          throwsA(const ExchangeRateProviderError.badStatus(503)));
    });
  });

  group('RateSyncPlanner', () {
    test('nothingCovered', () {
      final needed = DayRange(day('2024-01-01'), day('2024-01-31'));
      expect(RateSyncPlanner.missingRanges(covered: null, needed: needed), [needed]);
    });

    test('extendsBothSides', () {
      final ranges = RateSyncPlanner.missingRanges(
          covered: DayRange(day('2024-01-10'), day('2024-01-20')), needed: DayRange(day('2024-01-01'), day('2024-01-31')));
      expect(ranges, [DayRange(day('2024-01-01'), day('2024-01-09')), DayRange(day('2024-01-21'), day('2024-01-31'))]);
    });

    test('fullyCovered', () {
      expect(
          RateSyncPlanner.missingRanges(
              covered: DayRange(day('2024-01-01'), day('2024-02-01')), needed: DayRange(day('2024-01-05'), day('2024-01-31'))),
          isEmpty);
    });

    test('neededRangeHasPadding', () {
      final range = RateSyncPlanner.neededRange(earliestTransaction: day('2024-03-01'), today: day('2024-03-10'));
      expect(range, DayRange(day('2024-02-23'), day('2024-03-10')));
    });
  });

  group('CurrencyAPIProvider', () {
    test('parsesWantedQuotesOnly', () {
      const json = '{"date":"2026-12-01","eur":{"vnd":28250.72843971,"krw":1442.49576157,"btc":0.0000101,"usd":1.05}}';
      final rates = CurrencyAPIProvider.parse(utf8.encode(json), base: eur, wanted: {vnd, krw});
      expect(rates.length, 2);
      expect(rates.every((r) => r.day.iso == '2026-12-01' && r.base == eur), isTrue);
      expect(rates.firstWhere((r) => r.quote == vnd).rate, dec('28250.72843971'));
    });

    test('rejectsGarbage', () {
      expect(() => CurrencyAPIProvider.parse(utf8.encode('nope'), base: eur, wanted: {vnd}), throwsA(anything));
    });

    test('urlsAndEarliestDay', () {
      final provider = CurrencyAPIProvider();
      final urls = provider.requestURLs(day('2026-12-01'));
      expect(urls[0].toString(),
          'https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@2026-12-01/v1/currencies/eur.min.json');
      expect(urls[1].host, '2026-12-01.currency-api.pages.dev');
      expect(provider.earliestDay?.iso, '2024-03-02');
    });

    test('vndCrossesThroughEURToKRW', () {
      // ECB의 EUR→KRW + Currency API의 EUR→VND → VND→KRW 교차 환율.
      final d = day('2026-12-01');
      final table = ExchangeRateTable(rates: [
        ExchangeRate(day: d, base: eur, quote: krw, rate: dec('1442')),
        ExchangeRate(day: d, base: eur, quote: vnd, rate: dec('28250')),
      ]);
      final applied = table.rate(from: vnd, to: krw, on: d);
      expect(applied?.path, [vnd, eur, krw]);
      final diff = (applied!.rate - decimalDivide(dec('1442'), dec('28250'))).abs();
      expect(diff < dec('0.0000001'), isTrue);
    });

    // Swift 에는 없는 네트워크 경로 확인(MockClient).
    test('fetchRates 는 주 주소가 실패하면 예비 주소를 쓰고, 이른 날은 건너뛴다', () async {
      final requested = <String>[];
      final client = MockClient((request) async {
        requested.add(request.url.toString());
        if (request.url.host == 'cdn.jsdelivr.net') return http.Response('', 404);
        final iso = request.url.host.split('.').first;
        return http.Response('{"date":"$iso","eur":{"vnd":28000,"krw":1440}}', 200);
      });
      final rates = await CurrencyAPIProvider(client: client)
          .fetchRates(from: day('2024-02-29'), to: day('2024-03-03'), symbols: [vnd, eur]);
      expect(rates.map((r) => '${r.day.iso} ${r.quote}'), ['2024-03-02 VND', '2024-03-03 VND']);
      expect(requested.length, 4);
    });

    test('fetchRates 는 전부 실패하면 unreadable', () async {
      final client = MockClient((_) async => http.Response('', 500));
      await expectLater(
          CurrencyAPIProvider(client: client).fetchRates(from: day('2026-12-01'), to: day('2026-12-02'), symbols: [vnd]),
          throwsA(ExchangeRateProviderError.unreadable));
    });
  });
}
