// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get appTitle => 'MoneyBook';

  @override
  String get tabTransactions => '交易';

  @override
  String get tabCalendar => '日历';

  @override
  String get tabAccounts => '资产';

  @override
  String get tabStatistics => '统计';

  @override
  String get tabSettings => '设置';

  @override
  String get addTransaction => '添加交易';

  @override
  String get comingSoon => '即将推出';

  @override
  String get emptyTransactions => '还没有交易';

  @override
  String get settingsFamily => '家庭账本';

  @override
  String get settingsFamilyHint => '邀请家人，并将共用账户与个人账户分开';

  @override
  String get settingsLanguage => '语言';

  @override
  String get settingsAbout => '应用信息';

  @override
  String get income => '收入';

  @override
  String get expense => '支出';

  @override
  String get total => '合计';
}
