// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Japanese (`ja`).
class AppLocalizationsJa extends AppLocalizations {
  AppLocalizationsJa([String locale = 'ja']) : super(locale);

  @override
  String get appTitle => 'MoneyBook';

  @override
  String get tabTransactions => '取引';

  @override
  String get tabCalendar => 'カレンダー';

  @override
  String get tabAccounts => '資産';

  @override
  String get tabStatistics => '統計';

  @override
  String get tabSettings => '設定';

  @override
  String get addTransaction => '取引を追加';

  @override
  String get comingSoon => '近日公開';

  @override
  String get emptyTransactions => '取引はまだありません';

  @override
  String get settingsFamily => '家族の家計簿';

  @override
  String get settingsFamilyHint => '家族を招待し、共有口座と個人口座を分けます';

  @override
  String get settingsLanguage => '言語';

  @override
  String get settingsAbout => 'アプリ情報';

  @override
  String get income => '収入';

  @override
  String get expense => '支出';

  @override
  String get total => '合計';
}
