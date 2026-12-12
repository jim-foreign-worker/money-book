import 'dart:ui' show PlatformDispatcher;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/week_start.dart';

/// 앱 안 언어 설정. Swift AppLanguage 대응. Flutter 는 다시 시작하지 않고 바로 바뀐다.
enum AppLanguage {
  system,
  ko,
  en,
  vi,
  zh,
  ja,
  th,
  id,
  ru,
  es,
  pt,
  tr,
  fr;

  static const storageKey = 'appLanguage';

  /// 언어 이름은 그 언어로(바꾼 뒤에도 찾을 수 있게). system 은 tr() 로 번역해서 쓴다.
  String get nativeTitle => switch (this) {
        system => '시스템 설정 따르기',
        ko => '한국어',
        en => 'English',
        vi => 'Tiếng Việt',
        zh => '简体中文',
        ja => '日本語',
        th => 'ไทย',
        id => 'Bahasa Indonesia',
        ru => 'Русский',
        es => 'Español',
        pt => 'Português',
        tr => 'Türkçe',
        fr => 'Français',
      };

  Locale? get locale => this == system ? null : Locale(name);

  static AppLanguage fromName(String? name) =>
      AppLanguage.values.firstWhere((l) => l.name == name, orElse: () => AppLanguage.system);
}

/// main() 에서 미리 읽어 override. 테스트는 기본값(system).
final initialLanguageProvider = Provider<AppLanguage>((ref) => AppLanguage.system);

class LanguageNotifier extends Notifier<AppLanguage> {
  @override
  AppLanguage build() => ref.watch(initialLanguageProvider);

  Future<void> set(AppLanguage language) async {
    state = language;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppLanguage.storageKey, language.name);
  }
}

final languageProvider = NotifierProvider<LanguageNotifier, AppLanguage>(LanguageNotifier.new);

/// 서버가 보내는 메일의 언어: 앱 언어, 시스템 설정이면 기기 언어. 앱이 지원하지 않는 언어면 영어.
/// 메일 문구는 supabase/templates/*.html·config.jsonc 제목에 12개 언어가 있다(tool/email_langs.py).
/// 서버 템플릿에 없는 언어가 오면 서버는 한국어·영어·베트남어를 함께 보낸다.
String emailLanguageOf(AppLanguage app, Locale device) {
  final code = app.locale?.languageCode ?? device.languageCode;
  return {for (final l in AppLanguage.values) if (l != AppLanguage.system) l.name}.contains(code) ? code : 'en';
}

Future<AppLanguage> loadLanguage() async {
  final prefs = await SharedPreferences.getInstance();
  return AppLanguage.fromName(prefs.getString(AppLanguage.storageKey));
}

/// 달력의 주 시작 요일 설정. auto 는 기기의 지역을 따른다(한국·미국 일요일, 베트남·영국 월요일 …).
enum WeekStart {
  auto,
  sunday,
  monday;

  static const storageKey = 'weekStart';

  static WeekStart fromName(String? name) =>
      WeekStart.values.firstWhere((w) => w.name == name, orElse: () => WeekStart.auto);
}

final initialWeekStartProvider = Provider<WeekStart>((ref) => WeekStart.auto);

class WeekStartNotifier extends Notifier<WeekStart> {
  @override
  WeekStart build() => ref.watch(initialWeekStartProvider);

  Future<void> set(WeekStart value) async {
    state = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(WeekStart.storageKey, value.name);
  }
}

final weekStartProvider = NotifierProvider<WeekStartNotifier, WeekStart>(WeekStartNotifier.new);

Future<WeekStart> loadWeekStart() async {
  final prefs = await SharedPreferences.getInstance();
  return WeekStart.fromName(prefs.getString(WeekStart.storageKey));
}

/// 기기의 지역. 앱 언어를 바꿔도 지역은 기기 설정을 따른다. 테스트에서 바꿀 수 있게 provider 로 둔다.
final deviceLocaleProvider = Provider<Locale>((ref) => PlatformDispatcher.instance.locale);

/// 달력이 실제로 쓰는 주 시작 요일 (DateTime.weekday: 7 = 일요일, 1 = 월요일, 6 = 토요일).
final firstWeekdayProvider = Provider<int>((ref) {
  switch (ref.watch(weekStartProvider)) {
    case WeekStart.sunday:
      return DateTime.sunday;
    case WeekStart.monday:
      return DateTime.monday;
    case WeekStart.auto:
      final device = ref.watch(deviceLocaleProvider);
      return firstWeekdayFor(countryCode: device.countryCode, languageCode: device.languageCode);
  }
});
