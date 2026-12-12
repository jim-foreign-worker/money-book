import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_book/app/app_settings.dart';

/// 서버가 보내는 메일의 언어: 앱 언어 → 기기 언어 → 영어.
void main() {
  test('앱 언어를 정했으면 그 언어', () {
    expect(emailLanguageOf(AppLanguage.vi, const Locale('ko')), 'vi');
    expect(emailLanguageOf(AppLanguage.ko, const Locale('en')), 'ko');
  });

  test('시스템 설정이면 기기 언어, 지원하지 않는 언어면 영어', () {
    expect(emailLanguageOf(AppLanguage.system, const Locale('vi', 'VN')), 'vi');
    expect(emailLanguageOf(AppLanguage.system, const Locale('ja')), 'en');
  });

  test('화면만 번역된 언어(중국어·일본어·태국어)는 메일 템플릿이 없어 영어', () {
    expect(emailLanguageOf(AppLanguage.zh, const Locale('ko')), 'en');
    expect(emailLanguageOf(AppLanguage.th, const Locale('ko')), 'en');
  });
}
