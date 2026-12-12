import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:powersync/powersync.dart';

import '../core/currency_code.dart';
import '../l10n/tr.dart';
import '../services/cloud_config.dart';
import 'models.dart';
import 'repository.dart';
import 'schema.dart';

/// 지금 쓰는 가계부. 앱은 main() 에서 세션(로그인·가계부 고르기)의 가계부로, 테스트는 값으로 override.
final repositoryProvider = Provider<LedgerRepository>((ref) => throw UnimplementedError('override 필요'));

/// 기기 안 DB 를 연다.
Future<PowerSyncDatabase> openDatabase({String? directory}) async {
  final dir = directory ?? (await getApplicationSupportDirectory()).path;
  await Directory(dir).create(recursive: true);
  final db = PowerSyncDatabase(schema: schema, path: p.join(dir, CloudConfig.isDev ? 'moneybook-dev.db' : 'moneybook.db'));
  await db.initialize();
  return db;
}

/// 기기 안 DB 를 열고 기본값을 만든다(로그인 없이 쓰는 가계부, 테스트용).
Future<LedgerRepository> openRepository({String? directory}) async {
  final db = await openDatabase(directory: directory);
  final language = ui.PlatformDispatcher.instance.locale.languageCode;
  // 기본 계좌·분류 이름은 기기 언어로. 앱이 모르는 언어면 화면(시스템 언어)과 같이 영어로 만든다.
  final nameLanguage = Tr.languages.contains(language) ? language : 'en';
  final household = await LedgerRepository.ensureDefaults(db,
      baseCurrency: localeCurrency(), name: (ko) => Tr.translate(nameLanguage, ko));
  return LedgerRepository(db, household);
}

/// 첫 실행 기준 통화: 기기 지역으로 추정(한국 KRW, 베트남 VND, 미국 USD …). 모르면 KRW.
CurrencyCode localeCurrency() {
  final locale = ui.PlatformDispatcher.instance.locale;
  const byCountry = {
    'KR': 'KRW', 'VN': 'VND', 'US': 'USD', 'JP': 'JPY', 'CN': 'CNY', 'GB': 'GBP', 'AU': 'AUD', 'CA': 'CAD',
    'SG': 'SGD', 'HK': 'HKD', 'TH': 'THB', 'TW': 'TWD', 'PH': 'PHP', 'ID': 'IDR', 'MY': 'MYR', 'CH': 'CHF', 'NZ': 'NZD',
    'DE': 'EUR', 'FR': 'EUR', 'IT': 'EUR', 'ES': 'EUR', 'NL': 'EUR', 'PT': 'EUR',
    'BR': 'BRL', 'MX': 'MXN', 'AR': 'ARS', 'CO': 'COP', 'CL': 'CLP', 'PE': 'PEN', 'TR': 'TRY', 'RU': 'RUB',
    'KZ': 'KZT', 'UZ': 'UZS', 'KG': 'KGS', 'MN': 'MNT', 'IN': 'INR', 'KH': 'KHR',
    'BE': 'EUR', 'LU': 'EUR', 'AT': 'EUR', 'IE': 'EUR', 'FI': 'EUR', 'GR': 'EUR', 'SN': 'XOF', 'CI': 'XOF', 'MA': 'MAD',
  };
  final byLanguage = {'ko': 'KRW', 'vi': 'VND', 'ja': 'JPY', 'zh': 'CNY', 'th': 'THB', 'id': 'IDR', 'ru': 'RUB', 'tr': 'TRY', 'pt': 'BRL', 'fr': 'EUR'};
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
final rejectedUploadsProvider = StreamProvider<List<RejectedUpload>>((ref) => ref.watch(repositoryProvider).watchRejectedUploads());
final importBatchesProvider = StreamProvider<List<ImportBatch>>((ref) => ref.watch(repositoryProvider).watchImportBatches());
