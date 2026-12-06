// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Korean (`ko`).
class AppLocalizationsKo extends AppLocalizations {
  AppLocalizationsKo([String locale = 'ko']) : super(locale);

  @override
  String get appTitle => '머니북';

  @override
  String get tabTransactions => '거래';

  @override
  String get tabCalendar => '달력';

  @override
  String get tabAccounts => '자산';

  @override
  String get tabStatistics => '통계';

  @override
  String get tabSettings => '설정';

  @override
  String get addTransaction => '거래 추가';

  @override
  String get comingSoon => '준비 중입니다';

  @override
  String get emptyTransactions => '아직 거래가 없습니다';

  @override
  String get settingsFamily => '가족 가계부';

  @override
  String get settingsFamilyHint => '가족을 초대하고 공동·개인 계좌를 나눕니다';

  @override
  String get settingsLanguage => '언어';

  @override
  String get settingsAbout => '앱 정보';

  @override
  String get income => '수입';

  @override
  String get expense => '지출';

  @override
  String get total => '합계';
}
