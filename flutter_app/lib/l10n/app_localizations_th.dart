// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Thai (`th`).
class AppLocalizationsTh extends AppLocalizations {
  AppLocalizationsTh([String locale = 'th']) : super(locale);

  @override
  String get appTitle => 'MoneyBook';

  @override
  String get tabTransactions => 'รายการ';

  @override
  String get tabCalendar => 'ปฏิทิน';

  @override
  String get tabAccounts => 'สินทรัพย์';

  @override
  String get tabStatistics => 'สถิติ';

  @override
  String get tabSettings => 'ตั้งค่า';

  @override
  String get addTransaction => 'เพิ่มรายการ';

  @override
  String get comingSoon => 'เร็ว ๆ นี้';

  @override
  String get emptyTransactions => 'ยังไม่มีรายการ';

  @override
  String get settingsFamily => 'บัญชีครอบครัว';

  @override
  String get settingsFamilyHint =>
      'เชิญครอบครัวและแยกบัญชีร่วมออกจากบัญชีส่วนตัว';

  @override
  String get settingsLanguage => 'ภาษา';

  @override
  String get settingsAbout => 'ข้อมูลแอป';

  @override
  String get income => 'รายรับ';

  @override
  String get expense => 'รายจ่าย';

  @override
  String get total => 'รวม';
}
