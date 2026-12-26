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
  await repairPhotoPaths(db, p.join(dir, 'attachments'));
  return db;
}

/// iOS 는 앱을 업데이트하면 앱 폴더 경로가 바뀔 수 있다. 옛 경로로 적힌 사진을 지금 폴더의 같은 이름 파일로 잇는다.
/// 사진 동기화보다 먼저 해야 한다: 파일이 없다고 보면 올리지 않고 넘어간다.
Future<void> repairPhotoPaths(PowerSyncDatabase db, String folder) async {
  final rows = await db.getAll('SELECT id, image_path, thumb_path FROM attachment_files');
  String? repaired(String? path) {
    if (path == null || p.dirname(path) == folder) return path;
    final moved = p.join(folder, p.basename(path));
    return !File(path).existsSync() && File(moved).existsSync() ? moved : path;
  }

  for (final r in rows) {
    final oldImage = r['image_path'] as String?, oldThumb = r['thumb_path'] as String?;
    final image = repaired(oldImage), thumb = repaired(oldThumb);
    if (image == oldImage && thumb == oldThumb) continue;
    await db.execute('UPDATE attachment_files SET image_path = ?, thumb_path = ? WHERE id = ?', [image, thumb, r['id']]);
  }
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

/// 첫 실행 기준 통화: 기기 지역으로 추정(한국 KRW, 베트남 VND, 미국 USD …).
CurrencyCode localeCurrency() {
  final locale = ui.PlatformDispatcher.instance.locale;
  return CurrencyCode.tryParse(currencyForLocale(locale.countryCode, locale.languageCode))!;
}

/// 나라 → 언어 순으로 고른다. 둘 다 모르면 USD(한국어 기기는 언어에서 KRW 가 먼저 잡힌다).
String currencyForLocale(String? countryCode, String languageCode) {
  const byCountry = {
    'KR': 'KRW', 'VN': 'VND', 'US': 'USD', 'JP': 'JPY', 'CN': 'CNY', 'GB': 'GBP', 'AU': 'AUD', 'CA': 'CAD',
    'SG': 'SGD', 'HK': 'HKD', 'TH': 'THB', 'TW': 'TWD', 'PH': 'PHP', 'ID': 'IDR', 'MY': 'MYR', 'CH': 'CHF', 'NZ': 'NZD',
    'DE': 'EUR', 'FR': 'EUR', 'IT': 'EUR', 'ES': 'EUR', 'NL': 'EUR', 'PT': 'EUR',
    'BE': 'EUR', 'LU': 'EUR', 'AT': 'EUR', 'IE': 'EUR', 'FI': 'EUR', 'GR': 'EUR',
    'EE': 'EUR', 'LV': 'EUR', 'LT': 'EUR', 'SK': 'EUR', 'SI': 'EUR', 'HR': 'EUR', 'MT': 'EUR', 'CY': 'EUR',
    'BR': 'BRL', 'MX': 'MXN', 'AR': 'ARS', 'CO': 'COP', 'CL': 'CLP', 'PE': 'PEN', 'UY': 'UYU', 'PY': 'PYG',
    'BO': 'BOB', 'VE': 'VES', 'GT': 'GTQ', 'HN': 'HNL', 'NI': 'NIO', 'CR': 'CRC', 'DO': 'DOP', 'CU': 'CUP',
    'EC': 'USD', 'SV': 'USD', 'PA': 'USD', 'PR': 'USD',
    'TR': 'TRY', 'RU': 'RUB', 'KZ': 'KZT', 'UZ': 'UZS', 'KG': 'KGS', 'MN': 'MNT', 'IN': 'INR', 'KH': 'KHR',
    'SN': 'XOF', 'CI': 'XOF', 'MA': 'MAD',
  };
  const byLanguage = {
    'ko': 'KRW', 'vi': 'VND', 'ja': 'JPY', 'zh': 'CNY', 'th': 'THB', 'id': 'IDR', 'ru': 'RUB', 'tr': 'TRY',
    'pt': 'BRL', 'fr': 'EUR',
  };
  return byCountry[countryCode] ?? byLanguage[languageCode] ?? 'USD';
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
/// 카드사 청구 금액이 아직 안 나온 해외 결제.
final billingPendingProvider = StreamProvider<List<Txn>>((ref) => ref.watch(repositoryProvider).watchBillingPending());
final refundPendingProvider = StreamProvider<List<Txn>>((ref) => ref.watch(repositoryProvider).watchRefundPending());
final messageTransactionsProvider = StreamProvider<List<Txn>>((ref) => ref.watch(repositoryProvider).watchMessageTransactions());
final rejectedUploadsProvider = StreamProvider<List<RejectedUpload>>((ref) => ref.watch(repositoryProvider).watchRejectedUploads());
final resetBackupsProvider = StreamProvider<List<ResetBackup>>((ref) => ref.watch(repositoryProvider).watchResetBackups());
final importBatchesProvider = StreamProvider<List<ImportBatch>>((ref) => ref.watch(repositoryProvider).watchImportBatches());
