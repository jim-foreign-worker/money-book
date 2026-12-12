// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Spanish Castilian (`es`).
class AppLocalizationsEs extends AppLocalizations {
  AppLocalizationsEs([String locale = 'es']) : super(locale);

  @override
  String get appTitle => 'MoneyBook';

  @override
  String get tabTransactions => 'Movimientos';

  @override
  String get tabCalendar => 'Calendario';

  @override
  String get tabAccounts => 'Activos';

  @override
  String get tabStatistics => 'Estadísticas';

  @override
  String get tabSettings => 'Ajustes';

  @override
  String get addTransaction => 'Añadir movimiento';

  @override
  String get comingSoon => 'Próximamente';

  @override
  String get emptyTransactions => 'Aún no hay movimientos';

  @override
  String get settingsFamily => 'Finanzas en familia';

  @override
  String get settingsFamilyHint =>
      'Invita a tu familia y separa las cuentas compartidas de las personales';

  @override
  String get settingsLanguage => 'Idioma';

  @override
  String get settingsAbout => 'Acerca de la app';

  @override
  String get income => 'Ingresos';

  @override
  String get expense => 'Gastos';

  @override
  String get total => 'Total';
}
