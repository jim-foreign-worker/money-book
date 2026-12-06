// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Vietnamese (`vi`).
class AppLocalizationsVi extends AppLocalizations {
  AppLocalizationsVi([String locale = 'vi']) : super(locale);

  @override
  String get appTitle => 'Sổ Thu Chi';

  @override
  String get tabTransactions => 'Giao dịch';

  @override
  String get tabCalendar => 'Lịch';

  @override
  String get tabAccounts => 'Tài sản';

  @override
  String get tabStatistics => 'Thống kê';

  @override
  String get tabSettings => 'Cài đặt';

  @override
  String get addTransaction => 'Thêm giao dịch';

  @override
  String get comingSoon => 'Sắp ra mắt';

  @override
  String get emptyTransactions => 'Chưa có giao dịch nào';

  @override
  String get settingsFamily => 'Sổ gia đình';

  @override
  String get settingsFamilyHint =>
      'Mời gia đình và tách tài khoản chung với tài khoản riêng';

  @override
  String get settingsLanguage => 'Ngôn ngữ';

  @override
  String get settingsAbout => 'Thông tin ứng dụng';

  @override
  String get income => 'Thu nhập';

  @override
  String get expense => 'Chi tiêu';

  @override
  String get total => 'Tổng';
}
