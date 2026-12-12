import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';

/// 화면 문구 번역. **한국어 원문이 키**다(기존 Swift 앱 Localizable.xcstrings 와 같은 키).
///
/// - 번역은 assets/i18n/strings.json: {"한국어": {"en": "...", "vi": "...", "zh": "...", "ja": "...", "th": "..."}}
/// - 자리표시자는 Swift 와 같다: %@, %lld(순서대로), %1$@, %2$@(번호로).
/// - 단수형은 "en#one" 같은 칸에 둔다(%lld 가 1일 때, 프랑스어·포르투갈어는 0도). 러시아어는 수와 상관없는 표현을 쓴다.
/// - 번역이 없으면 영어, 그것도 없으면 한국어 원문(새 문구는 strings.json 에 모든 언어를 추가한다. 테스트가 빠진 칸을 잡는다).
/// - 한국어 문장을 DB 에 저장하지 않는다. 저장은 코드 값(enum name 등)으로, 보여 줄 때 tr() 한다.
class Tr {
  Tr._();

  /// 앱 화면 언어(ko 는 원문). strings.json 의 칸과 같다.
  static const languages = {'ko', 'en', 'vi', 'zh', 'ja', 'th', 'id', 'ru', 'es', 'pt', 'tr', 'fr'};

  static Map<String, Map<String, String>> _table = const {};

  static Future<void> load() async {
    final raw = jsonDecode(await rootBundle.loadString('assets/i18n/strings.json')) as Map<String, dynamic>;
    _table = raw.map((k, v) => MapEntry(k, (v as Map<String, dynamic>).cast<String, String>()));
  }

  /// 테스트용.
  static void setTable(Map<String, Map<String, String>> table) => _table = table;

  static String translate(String languageCode, String ko, [List<Object?> args = const []]) {
    if (languageCode == 'ko') return format(ko, args);
    final row = _table[ko];
    final lang = row?[languageCode] != null ? languageCode : 'en';
    final template = row?[lang] ?? ko;
    // 단수형: "en#one" 칸이 있고 %lld 값이 그 언어의 단수면 그 칸을 쓴다.
    final one = row?['$lang#one'];
    final n = one == null ? null : _count(template, args);
    return format(n != null && isOne(lang, n) ? one! : template, args);
  }

  /// 단수(one)로 읽는 수. 프랑스어·포르투갈어(브라질)는 0도 단수다(CLDR).
  static bool isOne(String languageCode, int n) =>
      n == 1 || (n == 0 && (languageCode == 'fr' || languageCode == 'pt'));

  /// 템플릿의 첫 %lld 에 들어갈 값.
  static int? _count(String template, List<Object?> args) {
    var next = 0;
    for (final m in _placeholder.allMatches(template)) {
      final index = m.group(1) != null ? int.parse(m.group(1)!) - 1 : next++;
      if (m.group(2) == 'lld') {
        final v = index < args.length ? args[index] : null;
        return v is int ? v : null;
      }
    }
    return null;
  }

  static final _placeholder = RegExp(r'%(?:(\d+)\$)?(@|lld|d|s)');

  static String format(String template, List<Object?> args) {
    if (args.isEmpty) return template;
    var next = 0;
    return template.replaceAllMapped(_placeholder, (m) {
      final index = m.group(1) != null ? int.parse(m.group(1)!) - 1 : next++;
      return index < args.length ? '${args[index]}' : m.group(0)!;
    });
  }
}

/// `tr(context, '예산 설정')`, `tr(context, '%@ 초과', [amount])`
String tr(BuildContext context, String ko, [List<Object?> args = const []]) =>
    Tr.translate(Localizations.localeOf(context).languageCode, ko, args);
