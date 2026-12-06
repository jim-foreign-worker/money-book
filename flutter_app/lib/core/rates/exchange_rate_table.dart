import 'package:decimal/decimal.dart';

import '../currency_code.dart';
import '../local_day.dart';
import '../money.dart';

/// Swift `Decimal` 나눗셈에 해당하는 소수 자리수. Dart `Decimal / Decimal` 은 Rational 이라
/// 무한소수는 이 자리수에서 자른다(Swift Decimal 은 유효숫자 38자리).
const int decimalDivisionScale = 28;

/// a / b 를 Decimal 로. 나누어떨어지면 정확한 값, 아니면 [decimalDivisionScale] 자리에서 자른다.
Decimal decimalDivide(Decimal a, Decimal b) =>
    (a / b).toDecimal(scaleOnInfinitePrecision: decimalDivisionScale);

enum RateSource {
  /// 환율 API에서 받은 값.
  provider,

  /// 사용자가 직접 입력한 값. 같은 날짜면 API 값보다 우선한다.
  manual;

  static RateSource? fromName(String? name) {
    for (final s in values) {
      if (s.name == name) return s;
    }
    return null;
  }
}

/// 고시일 하루치 환율 한 건. `1 base = rate quote`.
class ExchangeRate {
  const ExchangeRate({
    required this.day,
    required this.base,
    required this.quote,
    required this.rate,
    this.source = RateSource.provider,
  });

  final LocalDay day;
  final CurrencyCode base;
  final CurrencyCode quote;
  final Decimal rate;
  final RateSource source;

  @override
  bool operator ==(Object other) =>
      other is ExchangeRate &&
      other.day == day &&
      other.base == base &&
      other.quote == quote &&
      other.rate == rate &&
      other.source == source;

  @override
  int get hashCode => Object.hash(day, base, quote, rate, source);

  @override
  String toString() => 'ExchangeRate($day 1 $base = $rate $quote, ${source.name})';
}

/// 실제로 적용된 환율과 그 근거.
class AppliedRate {
  const AppliedRate({required this.rate, required this.publishedDay, required this.isManual, required this.path});

  /// `1 from = rate to`.
  final Decimal rate;

  /// 적용한 고시일. 같은 통화면 null. 교차 환율이면 두 고시일 중 이른 날.
  final LocalDay? publishedDay;
  final bool isManual;

  /// 계산 경로. 직접 [USD, KRW], 교차 [USD, EUR, KRW].
  final List<CurrencyCode> path;

  bool get isCross => path.length > 2;

  static AppliedRate identity(CurrencyCode currency) =>
      AppliedRate(rate: Decimal.one, publishedDay: null, isManual: false, path: [currency]);

  @override
  bool operator ==(Object other) =>
      other is AppliedRate &&
      other.rate == rate &&
      other.publishedDay == publishedDay &&
      other.isManual == isManual &&
      _listEquals(other.path, path);

  @override
  int get hashCode => Object.hash(rate, publishedDay, isManual, Object.hashAll(path));
}

/// 환산 결과.
class ConvertedAmount {
  const ConvertedAmount({required this.original, required this.converted, required this.applied});

  final Money original;
  final Money converted;
  final AppliedRate applied;

  @override
  bool operator ==(Object other) =>
      other is ConvertedAmount && other.original == original && other.converted == converted && other.applied == applied;

  @override
  int get hashCode => Object.hash(original, converted, applied);
}

/// 날짜별 환율표. 기획서 F24 규칙을 구현한다.
///
/// 거래일 d의 환율 = 고시일 ≤ d 인 가장 최근 고시일 d* 의 환율.
/// 1. 같은 고시일이면 수동 입력 값이 API 값보다 우선한다.
/// 2. 직접 환율(A→B)이 없으면 역환율(B→A의 역수)을 쓴다.
/// 3. 둘 다 없으면 기준 통화(EUR, USD)를 거친 교차 환율을 쓴다. 예: USD→KRW = (EUR→KRW) / (EUR→USD)
/// 4. 후보가 여럿이면 고시일이 최근인 것 → 수동 입력 → 경로가 짧은 것 순으로 고른다.
/// 5. 거래일보다 [maxLookbackDays]일 넘게 오래된 환율은 쓰지 않는다(누락으로 보고 사용자에게 알린다).
class ExchangeRateTable {
  ExchangeRateTable({
    Iterable<ExchangeRate> rates = const [],
    List<CurrencyCode>? pivots,
    this.maxLookbackDays = 14,
  }) : pivots = pivots ?? [CurrencyCode.eur, CurrencyCode.usd] {
    for (final rate in rates) {
      insert(rate);
    }
  }

  List<CurrencyCode> pivots;
  int maxLookbackDays;

  final Map<_Pair, _Series> _series = {};

  bool get isEmpty => _series.isEmpty;

  /// 같은 쌍·날짜·출처가 이미 있으면 덮어쓴다.
  void insert(ExchangeRate rate) {
    if (rate.rate <= Decimal.zero || rate.base == rate.quote) return;
    _series
        .putIfAbsent(_Pair(rate.base, rate.quote), _Series.new)
        .set(rate.rate, rate.day, manual: rate.source == RateSource.manual);
  }

  /// 해당 쌍에서 가장 최근 API 고시일.
  LocalDay? latestProviderDay({required CurrencyCode base, required CurrencyCode quote}) {
    final series = _series[_Pair(base, quote)];
    if (series == null) return null;
    for (final day in series.days.reversed) {
      if (series.values[day]?.provider != null) return day;
    }
    return null;
  }

  AppliedRate? rate({required CurrencyCode from, required CurrencyCode to, required LocalDay on}) {
    if (from == to) return AppliedRate.identity(from);

    final candidates = <_Leg>[];
    final direct = _leg(from, to, on);
    if (direct != null) candidates.add(direct);
    for (final pivot in pivots) {
      if (pivot == from || pivot == to) continue;
      final a = _leg(from, pivot, on);
      final b = _leg(pivot, to, on);
      if (a == null || b == null) continue;
      candidates.add(_Leg(
        rate: a.rate * b.rate,
        day: a.day < b.day ? a.day : b.day,
        manual: a.manual || b.manual,
        path: [from, pivot, to],
      ));
    }
    if (candidates.isEmpty) return null;
    var best = candidates.first;
    for (final c in candidates.skip(1)) {
      if (c.isBetter(best)) best = c;
    }
    return AppliedRate(rate: best.rate, publishedDay: best.day, isManual: best.manual, path: best.path);
  }

  ConvertedAmount? convert(Money money, {required CurrencyCode to, required LocalDay on}) {
    final applied = rate(from: money.currency, to: to, on: on);
    if (applied == null) return null;
    return ConvertedAmount(original: money, converted: Money(money.amount * applied.rate, to), applied: applied);
  }

  // 내부

  _Leg? _directLeg(CurrencyCode from, CurrencyCode to, LocalDay day) {
    final found = _series[_Pair(from, to)]?.latest(day);
    if (found == null || day.dayNumber - found.day.dayNumber > maxLookbackDays) return null;
    final manual = found.rates.manual;
    if (manual != null) return _Leg(rate: manual, day: found.day, manual: true, path: [from, to]);
    final provider = found.rates.provider;
    if (provider != null) return _Leg(rate: provider, day: found.day, manual: false, path: [from, to]);
    return null;
  }

  /// 직접 또는 역환율 한 구간.
  _Leg? _leg(CurrencyCode from, CurrencyCode to, LocalDay day) {
    final d = _directLeg(from, to, day);
    final reverse = _directLeg(to, from, day);
    final i = reverse == null
        ? null
        : _Leg(rate: decimalDivide(Decimal.one, reverse.rate), day: reverse.day, manual: reverse.manual, path: [from, to]);
    if (d != null && i != null) return i.isBetter(d) ? i : d;
    return d ?? i;
  }
}

class _Pair {
  const _Pair(this.base, this.quote);

  final CurrencyCode base;
  final CurrencyCode quote;

  @override
  bool operator ==(Object other) => other is _Pair && other.base == base && other.quote == quote;

  @override
  int get hashCode => Object.hash(base, quote);
}

class _DayRates {
  Decimal? provider;
  Decimal? manual;
}

class _Series {
  final List<LocalDay> days = [];
  final Map<LocalDay, _DayRates> values = {};

  void set(Decimal rate, LocalDay day, {required bool manual}) {
    var rates = values[day];
    if (rates == null) {
      days.insert(_upperBound(days, day), day);
      rates = values[day] = _DayRates();
    }
    if (manual) {
      rates.manual = rate;
    } else {
      rates.provider = rate;
    }
  }

  ({LocalDay day, _DayRates rates})? latest(LocalDay onOrBefore) {
    final index = _upperBound(days, onOrBefore);
    if (index <= 0) return null;
    final found = days[index - 1];
    return (day: found, rates: values[found]!);
  }

  /// day보다 큰 첫 원소의 위치.
  static int _upperBound(List<LocalDay> days, LocalDay day) {
    var low = 0, high = days.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (days[mid] <= day) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }
}

class _Leg {
  const _Leg({required this.rate, required this.day, required this.manual, required this.path});

  final Decimal rate;
  final LocalDay day;
  final bool manual;
  final List<CurrencyCode> path;

  bool isBetter(_Leg other) {
    if (day != other.day) return day > other.day;
    if (manual != other.manual) return manual;
    return path.length < other.path.length;
  }
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
