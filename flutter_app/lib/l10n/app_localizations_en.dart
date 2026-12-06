// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Money Book';

  @override
  String get tabTransactions => 'Transactions';

  @override
  String get tabCalendar => 'Calendar';

  @override
  String get tabAccounts => 'Accounts';

  @override
  String get tabStatistics => 'Statistics';

  @override
  String get tabSettings => 'Settings';

  @override
  String get addTransaction => 'Add transaction';

  @override
  String get comingSoon => 'Coming soon';

  @override
  String get emptyTransactions => 'No transactions yet';

  @override
  String get settingsFamily => 'Family ledger';

  @override
  String get settingsFamilyHint =>
      'Invite family and separate shared and personal accounts';

  @override
  String get settingsLanguage => 'Language';

  @override
  String get settingsAbout => 'About';

  @override
  String get income => 'Income';

  @override
  String get expense => 'Expense';

  @override
  String get total => 'Total';
}
