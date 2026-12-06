import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 앱 안 언어 설정. Swift AppLanguage 대응. Flutter 는 다시 시작하지 않고 바로 바뀐다.
enum AppLanguage {
  system,
  ko,
  en,
  vi;

  static const storageKey = 'appLanguage';

  /// 언어 이름은 그 언어로(바꾼 뒤에도 찾을 수 있게). system 은 tr() 로 번역해서 쓴다.
  String get nativeTitle => switch (this) {
        system => '시스템 설정 따르기',
        ko => '한국어',
        en => 'English',
        vi => 'Tiếng Việt',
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

Future<AppLanguage> loadLanguage() async {
  final prefs = await SharedPreferences.getInstance();
  return AppLanguage.fromName(prefs.getString(AppLanguage.storageKey));
}
