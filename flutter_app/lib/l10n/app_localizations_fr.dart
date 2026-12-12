// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for French (`fr`).
class AppLocalizationsFr extends AppLocalizations {
  AppLocalizationsFr([String locale = 'fr']) : super(locale);

  @override
  String get appTitle => 'MoneyBook';

  @override
  String get tabTransactions => 'Opérations';

  @override
  String get tabCalendar => 'Calendrier';

  @override
  String get tabAccounts => 'Patrimoine';

  @override
  String get tabStatistics => 'Statistiques';

  @override
  String get tabSettings => 'Réglages';

  @override
  String get addTransaction => 'Ajouter une opération';

  @override
  String get comingSoon => 'Bientôt disponible';

  @override
  String get emptyTransactions => 'Aucune opération pour l\'instant';

  @override
  String get settingsFamily => 'Budget familial';

  @override
  String get settingsFamilyHint =>
      'Invitez votre famille et séparez les comptes communs des comptes personnels';

  @override
  String get settingsLanguage => 'Langue';

  @override
  String get settingsAbout => 'À propos de l\'app';

  @override
  String get income => 'Revenus';

  @override
  String get expense => 'Dépenses';

  @override
  String get total => 'Total';
}
