// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Russian (`ru`).
class AppLocalizationsRu extends AppLocalizations {
  AppLocalizationsRu([String locale = 'ru']) : super(locale);

  @override
  String get appTitle => 'MoneyBook';

  @override
  String get tabTransactions => 'Операции';

  @override
  String get tabCalendar => 'Календарь';

  @override
  String get tabAccounts => 'Активы';

  @override
  String get tabStatistics => 'Статистика';

  @override
  String get tabSettings => 'Настройки';

  @override
  String get addTransaction => 'Добавить операцию';

  @override
  String get comingSoon => 'Скоро';

  @override
  String get emptyTransactions => 'Операций пока нет';

  @override
  String get settingsFamily => 'Семейный бюджет';

  @override
  String get settingsFamilyHint =>
      'Пригласите семью и разделите общие и личные счета';

  @override
  String get settingsLanguage => 'Язык';

  @override
  String get settingsAbout => 'О приложении';

  @override
  String get income => 'Доходы';

  @override
  String get expense => 'Расходы';

  @override
  String get total => 'Итого';
}
