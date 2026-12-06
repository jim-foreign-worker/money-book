import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:http/http.dart' as http;

import '../currency_code.dart';
import '../local_day.dart';
import 'exchange_rate_table.dart';

/// 환율 출처. 앱에는 서버가 없으므로 키 없이 부를 수 있는 공개 API를 기본으로 쓴다.
abstract class ExchangeRateProvider {
  String get name;

  /// 이 출처가 내려주는 환율의 기준 통화(예: ECB는 EUR).
  CurrencyCode get baseCurrency;

  /// 지원 통화. null이면 제한 없음.
  Set<CurrencyCode>? get supportedCurrencies;

  /// [from, to] 기간의 고시 환율. 주말·공휴일은 응답에 없어도 된다(환율표가 직전 고시일로 채운다).
  Future<List<ExchangeRate>> fetchRates({
    required LocalDay from,
    required LocalDay to,
    required List<CurrencyCode> symbols,
  });

  /// 이 날보다 이른 환율은 출처에 없다. 그 앞 구간은 요청하지 않는다(매번 빈 요청을 되풀이하지 않도록).
  LocalDay? get earliestDay => null;
}

class ExchangeRateProviderError implements Exception {
  const ExchangeRateProviderError.badStatus(int this.status);
  const ExchangeRateProviderError._unreadable() : status = null;

  static const unreadable = ExchangeRateProviderError._unreadable();

  /// badStatus 일 때 HTTP 상태 코드. unreadable 이면 null.
  final int? status;

  bool get isUnreadable => status == null;

  @override
  bool operator ==(Object other) => other is ExchangeRateProviderError && other.status == status;

  @override
  int get hashCode => status.hashCode;

  @override
  String toString() => status == null ? 'ExchangeRateProviderError.unreadable' : 'ExchangeRateProviderError.badStatus($status)';
}

int _compareRates(ExchangeRate a, ExchangeRate b) {
  final byDay = a.day.compareTo(b.day);
  return byDay != 0 ? byDay : a.quote.compareTo(b.quote);
}

/// JSON 숫자를 Decimal 로. dart:convert 는 숫자를 double 로 읽으므로 문자열을 거친다.
Decimal? _decimalFromJson(Object? value) {
  if (value is num) return Decimal.tryParse(value.toString());
  return null;
}

/// Frankfurter: ECB(유럽중앙은행) 고시 환율을 키 없이 주는 공개 API.
/// ECB는 VND 등 일부 통화를 고시하지 않는다 → 그런 통화는 수동 입력으로 채운다(기획서 오픈 이슈).
class FrankfurterProvider extends ExchangeRateProvider {
  FrankfurterProvider({Uri? baseURL, http.Client? client})
      : baseURL = baseURL ?? Uri.parse('https://api.frankfurter.dev/v1'),
        _client = client;

  final Uri baseURL;
  final http.Client? _client;

  @override
  String get name => 'Frankfurter (ECB)';

  @override
  CurrencyCode get baseCurrency => CurrencyCode.eur;

  static final Set<CurrencyCode> ecbCurrencies = {
    'AUD', 'BGN', 'BRL', 'CAD', 'CHF', 'CNY', 'CZK', 'DKK', 'EUR', 'GBP', 'HKD', 'HUF',
    'IDR', 'ILS', 'INR', 'ISK', 'JPY', 'KRW', 'MXN', 'MYR', 'NOK', 'NZD', 'PHP', 'PLN',
    'RON', 'SEK', 'SGD', 'THB', 'TRY', 'USD', 'ZAR',
  }.map((c) => CurrencyCode.tryParse(c)!).toSet();

  @override
  Set<CurrencyCode>? get supportedCurrencies => ecbCurrencies;

  Uri requestURL({required LocalDay from, required LocalDay to, required List<CurrencyCode> symbols}) {
    var base = baseURL.toString();
    if (base.endsWith('/')) base = base.substring(0, base.length - 1);
    final codes = symbols.map((c) => c.code).toList()..sort();
    return Uri.parse('$base/${from.iso}..${to.iso}?from=${baseCurrency.code}&to=${codes.join(',')}');
  }

  @override
  Future<List<ExchangeRate>> fetchRates({
    required LocalDay from,
    required LocalDay to,
    required List<CurrencyCode> symbols,
  }) async {
    final wanted = symbols.where((c) => c != baseCurrency && ecbCurrencies.contains(c)).toSet().toList();
    if (wanted.isEmpty || !(from <= to)) return [];
    final client = _client ?? http.Client();
    try {
      final response = await client.get(requestURL(from: from, to: to, symbols: wanted));
      if (response.statusCode != 200) throw ExchangeRateProviderError.badStatus(response.statusCode);
      return parse(response.bodyBytes);
    } finally {
      if (_client == null) client.close();
    }
  }

  /// 응답 예: {"base":"EUR","start_date":"2024-01-02","end_date":"2024-01-03","rates":{"2024-01-02":{"USD":1.0956,"KRW":1430.1}}}
  static List<ExchangeRate> parse(List<int> data) {
    Object? json;
    try {
      json = jsonDecode(utf8.decode(data));
    } catch (_) {
      throw ExchangeRateProviderError.unreadable;
    }
    if (json is! Map<String, dynamic>) throw ExchangeRateProviderError.unreadable;
    final baseText = json['base'];
    final rates = json['rates'];
    if (baseText is! String || rates is! Map<String, dynamic>) throw ExchangeRateProviderError.unreadable;
    final base = CurrencyCode.tryParse(baseText);
    if (base == null) throw ExchangeRateProviderError.unreadable;
    // Swift 는 디코딩이 통째로 실패하면 unreadable 이다: 안쪽 값이 숫자가 아니어도 실패로 본다.
    final parsed = <String, Map<String, Decimal>>{};
    for (final entry in rates.entries) {
      final quotes = entry.value;
      if (quotes is! Map<String, dynamic>) throw ExchangeRateProviderError.unreadable;
      final inner = <String, Decimal>{};
      for (final q in quotes.entries) {
        final rate = _decimalFromJson(q.value);
        if (rate == null) throw ExchangeRateProviderError.unreadable;
        inner[q.key] = rate;
      }
      parsed[entry.key] = inner;
    }

    final result = <ExchangeRate>[];
    for (final entry in parsed.entries) {
      final day = LocalDay.tryParseIso(entry.key);
      if (day == null) continue;
      for (final q in entry.value.entries) {
        final quote = CurrencyCode.tryParse(q.key);
        if (quote == null) continue;
        // JSON 숫자를 double로 거쳐 읽은 꼬리 오차를 없앤다(ECB 고시는 유효숫자 5~6자리).
        result.add(ExchangeRate(day: day, base: base, quote: quote, rate: q.value.round(scale: 10)));
      }
    }
    result.sort(_compareRates);
    return result;
  }
}

/// fawazahmed0 Currency API: 키 없이 쓰는 공개 환율(jsDelivr CDN, 하루 한 파일). ECB가 고시하지 않는 VND 등을 채운다.
/// 기준 통화를 EUR로 받아서, ECB 환율과 같은 EUR 축으로 교차 환산된다(VND→EUR→KRW).
/// 2024-03-02 이전 자료는 없다 → 그 전 거래는 수동 입력.
class CurrencyAPIProvider extends ExchangeRateProvider {
  CurrencyAPIProvider({this.concurrency = 6, http.Client? client}) : _client = client;

  /// 동시에 보내는 요청 수.
  int concurrency;
  final http.Client? _client;

  @override
  String get name => 'Currency API (fawazahmed0)';

  @override
  CurrencyCode get baseCurrency => CurrencyCode.eur;

  @override
  Set<CurrencyCode>? get supportedCurrencies => null;

  @override
  LocalDay? get earliestDay => LocalDay.tryParseIso('2024-03-02');

  /// 주 주소(jsDelivr)가 실패하면 예비 주소(Cloudflare Pages)를 쓴다.
  List<Uri> requestURLs(LocalDay day) {
    final file = 'v1/currencies/${baseCurrency.code.toLowerCase()}.min.json';
    return [
      Uri.parse('https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@${day.iso}/$file'),
      Uri.parse('https://${day.iso}.currency-api.pages.dev/$file'),
    ];
  }

  @override
  Future<List<ExchangeRate>> fetchRates({
    required LocalDay from,
    required LocalDay to,
    required List<CurrencyCode> symbols,
  }) async {
    final wanted = symbols.where((c) => c != baseCurrency).toSet();
    final earliest = earliestDay ?? from;
    final first = from < earliest ? earliest : from;
    if (wanted.isEmpty || !(first <= to)) return [];
    final days = <LocalDay>[];
    for (var day = first; day <= to; day = day.addingDays(1)) {
      days.add(day);
    }

    final client = _client ?? http.Client();
    final result = <ExchangeRate>[];
    var failures = 0;
    try {
      var next = 0;
      Future<void> worker() async {
        while (next < days.length) {
          final day = days[next++];
          final rates = await _fetchDay(client, day, wanted);
          if (rates != null) {
            result.addAll(rates);
          } else {
            failures += 1;
          }
        }
      }

      await Future.wait([for (var i = 0; i < (concurrency < 1 ? 1 : concurrency); i++) worker()]);
    } finally {
      if (_client == null) client.close();
    }
    // 전부 실패면 네트워크 문제로 본다(빈 결과로 성공 처리하지 않는다).
    if (result.isEmpty && failures > 0) throw ExchangeRateProviderError.unreadable;
    result.sort(_compareRates);
    return result;
  }

  /// 하루치. 그날 파일이 없으면(아직 안 올라온 오늘 등) null.
  Future<List<ExchangeRate>?> _fetchDay(http.Client client, LocalDay day, Set<CurrencyCode> wanted) async {
    for (final url in requestURLs(day)) {
      final http.Response response;
      try {
        response = await client.get(url);
      } catch (_) {
        continue;
      }
      if (response.statusCode != 200) continue;
      try {
        return parse(response.bodyBytes, base: baseCurrency, wanted: wanted);
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  /// 응답 예: {"date":"2026-12-01","eur":{"vnd":28250.72843971,"krw":1442.49576157, ...}}
  static List<ExchangeRate> parse(List<int> data, {required CurrencyCode base, required Set<CurrencyCode> wanted}) {
    Object? json;
    try {
      json = jsonDecode(utf8.decode(data));
    } catch (_) {
      throw ExchangeRateProviderError.unreadable;
    }
    if (json is! Map<String, dynamic>) throw ExchangeRateProviderError.unreadable;
    final dateText = json['date'];
    if (dateText is! String) throw ExchangeRateProviderError.unreadable;
    final baseKey = json.keys.where((k) => k != 'date').firstOrNull;
    if (baseKey == null) throw ExchangeRateProviderError.unreadable;
    final inner = json[baseKey];
    if (inner is! Map<String, dynamic>) throw ExchangeRateProviderError.unreadable;
    // 암호화폐 등 숫자가 아닌 값이 섞여도 통째로 실패하지 않게 하나씩 읽는다.
    final quotes = <String, Decimal>{};
    for (final entry in inner.entries) {
      final value = _decimalFromJson(entry.value);
      if (value != null) quotes[entry.key] = value;
    }
    final day = LocalDay.tryParseIso(dateText);
    if (day == null) throw ExchangeRateProviderError.unreadable;

    final sorted = wanted.toList()..sort();
    final result = <ExchangeRate>[];
    for (final quote in sorted) {
      final rate = quotes[quote.code.toLowerCase()];
      if (rate == null || rate <= Decimal.zero) continue;
      result.add(ExchangeRate(day: day, base: base, quote: quote, rate: rate.round(scale: 10)));
    }
    return result;
  }
}

/// 어느 기간 환율을 받아야 하는지 계산한다.
abstract final class RateSyncPlanner {
  /// 필요한 기간 중 아직 받지 않은 구간. covered는 지금까지 받은 [첫 날, 마지막 날].
  static List<DayRange> missingRanges({required DayRange? covered, required DayRange needed}) {
    if (covered == null) return [needed];
    final result = <DayRange>[];
    if (needed.lowerBound < covered.lowerBound) {
      final before = covered.lowerBound.addingDays(-1);
      result.add(DayRange(needed.lowerBound, needed.upperBound < before ? needed.upperBound : before));
    }
    if (needed.upperBound > covered.upperBound) {
      final after = covered.upperBound.addingDays(1);
      result.add(DayRange(needed.lowerBound > after ? needed.lowerBound : after, needed.upperBound));
    }
    return result;
  }

  /// 거래가 있는 가장 이른 날부터 오늘까지. 주말·연휴 앞쪽 고시일을 잡기 위해 앞으로 여유를 둔다.
  static DayRange neededRange({required LocalDay? earliestTransaction, required LocalDay today, int padding = 7}) {
    final earliest = earliestTransaction ?? today;
    final start = (earliest < today ? earliest : today).addingDays(-padding);
    return DayRange(start, today);
  }
}
