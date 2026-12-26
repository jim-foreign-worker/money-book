import '../core/currency_code.dart';
import '../core/local_day.dart';
import '../core/rates/exchange_rate_provider.dart';
import '../data/repository.dart';

/// 환율 갱신 결과.
class RateSyncResult {
  const RateSyncResult({required this.inserted, required this.unsupported});

  /// 새로 받은 환율 줄 수.
  final int inserted;

  /// 출처가 지원하지 않아 수동 입력이 필요한 통화.
  final List<CurrencyCode> unsupported;
}

/// 기본 출처: ECB(Frankfurter)를 먼저 쓰고, ECB가 고시하지 않는 통화(VND 등)는 Currency API로 채운다.
/// 둘 다 키 없이 쓰는 공개 API다(앱에 API 키를 넣지 않는다).
List<ExchangeRateProvider> defaultRateProviders() => [FrankfurterProvider(), CurrencyAPIProvider()];

/// 하루 한 번 환율을 받아 온다. Swift RateSyncService 대응.
///
/// 하루 한 번 거르기는 home_shell 이 SharedPreferences('lastRateSyncDay')로 한다. 여기서는 부르면 항상 받는다.
/// [force] 는 '지금 갱신' 버튼용 표시일 뿐 동작은 같다(빠진 구간만 받으므로 다시 불러도 안전하다).
Future<void> syncRatesIfDue(LedgerRepository repo, {bool force = false}) async {
  await syncRates(repo);
}

/// 환율 자동 갱신(F24). 거래가 있는 가장 이른 날부터 오늘까지, 통화별로 아직 받지 않은 구간만 요청한다.
/// 통화는 기준 통화, 계좌 통화, 해외 결제에 쓴 통화와 [extra].
/// 한 출처가 실패해도 다른 출처의 환율은 저장한다. 하나도 못 받았고 오류가 있었으면 그 오류를 던진다.
Future<RateSyncResult> syncRates(
  LedgerRepository repo, {
  List<ExchangeRateProvider>? providers,
  LocalDay? today,
  Set<CurrencyCode> extra = const {},
}) async {
  final db = repo.db;
  final now = today ?? LocalDay.today();
  final sources = providers ?? defaultRateProviders();

  final remaining = <CurrencyCode>{...extra};
  final household = await db.getOptional('SELECT base_currency FROM households WHERE id = ?', [repo.householdId]);
  final base = CurrencyCode.tryParse((household?['base_currency'] as String?) ?? '');
  if (base != null) remaining.add(base);
  for (final r in await db.getAll(
      'SELECT currency FROM accounts WHERE household_id = ? '
      'UNION SELECT original_currency FROM transactions WHERE household_id = ? AND original_currency IS NOT NULL',
      [repo.householdId, repo.householdId])) {
    final c = CurrencyCode.tryParse((r['currency'] as String?) ?? '');
    if (c != null) remaining.add(c);
  }

  final earliestRow = await db.get('SELECT MIN(day_number) AS d FROM transactions WHERE household_id = ?', [repo.householdId]);
  final earliestNumber = earliestRow['d'] as int?;
  final earliestDay = earliestNumber == null ? null : LocalDay.fromDayNumber(earliestNumber);

  // 이미 받은 구간(통화쌍별 첫 날~마지막 날)과 중복 확인용 키.
  final covered = <String, DayRange>{};
  for (final r in await db.getAll('SELECT base, quote, MIN(day_number) AS lo, MAX(day_number) AS hi FROM fetched_rates GROUP BY base, quote')) {
    covered['${r['base']}|${r['quote']}'] =
        DayRange(LocalDay.fromDayNumber(r['lo'] as int), LocalDay.fromDayNumber(r['hi'] as int));
  }
  final stored = (await db.getAll('SELECT day_number, base, quote FROM fetched_rates'))
      .map((r) => _key(r['day_number'] as int, r['base'] as String, r['quote'] as String))
      .toSet();

  var inserted = 0;
  Object? firstError;
  for (final provider in sources) {
    remaining.remove(provider.baseCurrency);
    final supported = provider.supportedCurrencies;
    final symbols = remaining.where((c) => supported == null || supported.contains(c)).toList()..sort();
    if (symbols.isEmpty) continue;
    remaining.removeAll(symbols);

    var needed = RateSyncPlanner.neededRange(earliestTransaction: earliestDay, today: now);
    final first = provider.earliestDay;
    if (first != null) {
      if (first > needed.upperBound) continue;
      needed = DayRange(first > needed.lowerBound ? first : needed.lowerBound, needed.upperBound);
    }

    // 통화마다 이미 받은 구간이 다르므로(나중에 추가한 통화) 통화별로 빠진 구간을 구해 묶어서 요청한다.
    final requests = <DayRange, List<CurrencyCode>>{};
    for (final symbol in symbols) {
      final have = covered['${provider.baseCurrency.code}|${symbol.code}'];
      for (final range in RateSyncPlanner.missingRanges(covered: have, needed: needed)) {
        requests.putIfAbsent(range, () => []).add(symbol);
      }
    }

    try {
      for (final entry in requests.entries) {
        final rates = await provider.fetchRates(from: entry.key.lowerBound, to: entry.key.upperBound, symbols: entry.value);
        final fresh = rates.where((r) => stored.add(_key(r.day.dayNumber, r.base.code, r.quote.code))).toList();
        if (fresh.isEmpty) continue;
        await repo.saveFetchedRates([
          for (final r in fresh) (day: r.day, base: r.base, quote: r.quote, rate: r.rate, source: provider.name),
        ]);
        inserted += fresh.length;
      }
    } catch (e) {
      firstError ??= e;
    }
  }
  if (inserted == 0 && firstError != null) throw firstError;
  return RateSyncResult(inserted: inserted, unsupported: remaining.toList()..sort());
}

String _key(int day, String base, String quote) => '$day|$base|$quote';
