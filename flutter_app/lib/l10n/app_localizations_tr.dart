// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Turkish (`tr`).
class AppLocalizationsTr extends AppLocalizations {
  AppLocalizationsTr([String locale = 'tr']) : super(locale);

  @override
  String get appTitle => 'MoneyBook';

  @override
  String get tabTransactions => 'İşlemler';

  @override
  String get tabCalendar => 'Takvim';

  @override
  String get tabAccounts => 'Varlıklar';

  @override
  String get tabStatistics => 'İstatistik';

  @override
  String get tabSettings => 'Ayarlar';

  @override
  String get addTransaction => 'İşlem ekle';

  @override
  String get comingSoon => 'Çok yakında';

  @override
  String get emptyTransactions => 'Henüz işlem yok';

  @override
  String get settingsFamily => 'Aile bütçesi';

  @override
  String get settingsFamilyHint =>
      'Aileni davet et, ortak hesapları kişisel hesaplardan ayır';

  @override
  String get settingsLanguage => 'Dil';

  @override
  String get settingsAbout => 'Uygulama hakkında';

  @override
  String get income => 'Gelir';

  @override
  String get expense => 'Gider';

  @override
  String get total => 'Toplam';
}
