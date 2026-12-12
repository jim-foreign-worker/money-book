import 'dart:io';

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
    expect(emailLanguageOf(AppLanguage.system, const Locale('ja')), 'ja');
    expect(emailLanguageOf(AppLanguage.system, const Locale('de')), 'en');
  });

  test('앱 언어 12개는 모두 메일도 그 언어', () {
    expect(emailLanguageOf(AppLanguage.zh, const Locale('ko')), 'zh');
    expect(emailLanguageOf(AppLanguage.fr, const Locale('ko')), 'fr');
    expect(emailLanguageOf(AppLanguage.pt, const Locale('ko')), 'pt');
  });

  test('서버 메일 템플릿·제목에 앱 언어가 모두 있다', () {
    final langs = [for (final l in AppLanguage.values) if (l != AppLanguage.system && l != AppLanguage.ko) l.name];
    final missing = <String>[];
    for (final f in Directory('../supabase/templates').listSync().whereType<File>().where((f) => f.path.endsWith('.html'))) {
      final s = f.readAsStringSync();
      for (final l in langs) {
        if (!s.contains('eq \$l "$l"')) missing.add('${f.path}: $l');
      }
    }
    final config = File('../supabase/config.jsonc').readAsStringSync();
    for (final l in langs) {
      if ('eq \$l \\"$l\\"'.allMatches(config).length < 6) missing.add('config.jsonc 제목: $l');
    }
    expect(missing, isEmpty);
  });
}
