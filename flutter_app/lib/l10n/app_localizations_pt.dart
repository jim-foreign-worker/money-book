// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Portuguese (`pt`).
class AppLocalizationsPt extends AppLocalizations {
  AppLocalizationsPt([String locale = 'pt']) : super(locale);

  @override
  String get appTitle => 'MoneyBook';

  @override
  String get tabTransactions => 'Lançamentos';

  @override
  String get tabCalendar => 'Calendário';

  @override
  String get tabAccounts => 'Patrimônio';

  @override
  String get tabStatistics => 'Estatísticas';

  @override
  String get tabSettings => 'Ajustes';

  @override
  String get addTransaction => 'Adicionar lançamento';

  @override
  String get comingSoon => 'Em breve';

  @override
  String get emptyTransactions => 'Nenhum lançamento ainda';

  @override
  String get settingsFamily => 'Finanças da família';

  @override
  String get settingsFamilyHint =>
      'Convide a família e separe as contas compartilhadas das pessoais';

  @override
  String get settingsLanguage => 'Idioma';

  @override
  String get settingsAbout => 'Sobre o app';

  @override
  String get income => 'Receitas';

  @override
  String get expense => 'Despesas';

  @override
  String get total => 'Total';
}
