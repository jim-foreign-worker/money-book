// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Indonesian (`id`).
class AppLocalizationsId extends AppLocalizations {
  AppLocalizationsId([String locale = 'id']) : super(locale);

  @override
  String get appTitle => 'MoneyBook';

  @override
  String get tabTransactions => 'Transaksi';

  @override
  String get tabCalendar => 'Kalender';

  @override
  String get tabAccounts => 'Aset';

  @override
  String get tabStatistics => 'Statistik';

  @override
  String get tabSettings => 'Pengaturan';

  @override
  String get addTransaction => 'Tambah transaksi';

  @override
  String get comingSoon => 'Segera hadir';

  @override
  String get emptyTransactions => 'Belum ada transaksi';

  @override
  String get settingsFamily => 'Buku keuangan keluarga';

  @override
  String get settingsFamilyHint =>
      'Undang keluarga dan pisahkan dompet bersama dari dompet pribadi';

  @override
  String get settingsLanguage => 'Bahasa';

  @override
  String get settingsAbout => 'Tentang aplikasi';

  @override
  String get income => 'Pemasukan';

  @override
  String get expense => 'Pengeluaran';

  @override
  String get total => 'Total';
}
