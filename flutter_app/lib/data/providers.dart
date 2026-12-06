import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:powersync/powersync.dart';

import '../core/currency_code.dart';
import '../l10n/tr.dart';
import 'models.dart';
import 'repository.dart';
import 'schema.dart';

/// 앱 시작 때 main() 에서 연 저장소를 넣는다(테스트는 override).
final repositoryProvider = Provider<LedgerRepository>((ref) => throw UnimplementedError('openRepository() 결과로 override'));

/// 기기 안 DB 를 열고 기본값을 만든다.
Future<LedgerRepository> openRepository({String? directory}) async {
  final dir = directory ?? (await getApplicationSupportDirectory()).path;
  await Directory(dir).create(recursive: true);
  final db = PowerSyncDatabase(schema: schema, path: p.join(dir, 'moneybook.db'));
  await db.initialize();
  final localeCurrency = _currencyForLocale(ui.PlatformDispatcher.instance.locale);
  final language = ui.PlatformDispatcher.instance.locale.languageCode;
  // 기본 계좌·분류 이름은 기기 언어로. 한국어·베트남어가 아니면 화면(시스템 언어)과 같이 영어로 만든다.
  final nameLanguage = const {'ko', 'vi'}.contains(language) ? language : 'en';
  final household = await LedgerRepository.ensureDefaults(db,
      baseCurrency: localeCurrency, name: (ko) => Tr.translate(nameLanguage, ko));
  return LedgerRepository(db, household);
}

/// 첫 실행 기준 통화: 기기 지역으로 추정(한국 KRW, 베트남 VND, 미국 USD …). 모르면 KRW.
CurrencyCode _currencyForLocale(ui.Locale locale) {
  const byCountry = {
    'KR': 'KRW', 'VN': 'VND', 'US': 'USD', 'JP': 'JPY', 'CN': 'CNY', 'GB': 'GBP', 'AU': 'AUD', 'CA': 'CAD',
    'SG': 'SGD', 'HK': 'HKD', 'TH': 'THB', 'TW': 'TWD', 'PH': 'PHP', 'ID': 'IDR', 'MY': 'MYR', 'CH': 'CHF', 'NZ': 'NZD',
    'DE': 'EUR', 'FR': 'EUR', 'IT': 'EUR', 'ES': 'EUR', 'NL': 'EUR',
  };
  final byLanguage = {'ko': 'KRW', 'vi': 'VND', 'ja': 'JPY'};
  final code = byCountry[locale.countryCode] ?? byLanguage[locale.languageCode] ?? 'KRW';
  return CurrencyCode.tryParse(code)!;
}

final householdProvider = StreamProvider<Household>((ref) => ref.watch(repositoryProvider).watchHousehold());
final accountsProvider = StreamProvider<List<Account>>((ref) => ref.watch(repositoryProvider).watchAccounts());
final groupsProvider = StreamProvider<List<AccountGroup>>((ref) => ref.watch(repositoryProvider).watchGroups());
final categoriesProvider = StreamProvider<List<Category>>((ref) => ref.watch(repositoryProvider).watchCategories());
final allTransactionsProvider = StreamProvider<List<Txn>>((ref) => ref.watch(repositoryProvider).watchAllTransactions());
final budgetsProvider = StreamProvider<List<Budget>>((ref) => ref.watch(repositoryProvider).watchBudgets());
final recurringRulesProvider = StreamProvider<List<RecurringRule>>((ref) => ref.watch(repositoryProvider).watchRecurringRules());
final ratesProvider = StreamProvider<List<RateRow>>((ref) => ref.watch(repositoryProvider).watchRates());
final pendingCancellationsProvider =
    StreamProvider<List<Txn>>((ref) => ref.watch(repositoryProvider).watchPendingCancellations());
final messageTransactionsProvider = StreamProvider<List<Txn>>((ref) => ref.watch(repositoryProvider).watchMessageTransactions());
final importBatchesProvider = StreamProvider<List<ImportBatch>>((ref) => ref.watch(repositoryProvider).watchImportBatches());
