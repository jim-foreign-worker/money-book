import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';

/// 화면 문구 번역. **한국어 원문이 키**다(기존 Swift 앱 Localizable.xcstrings 와 같은 키).
///
/// - 번역은 assets/i18n/strings.json: {"한국어": {"en": "...", "vi": "...", "zh": "...", "ja": "...", "th": "..."}}
/// - 자리표시자는 Swift 와 같다: %@, %lld(순서대로), %1$@, %2$@(번호로).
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
    final template = languageCode == 'ko' ? ko : (_table[ko]?[languageCode] ?? _table[ko]?['en'] ?? ko);
    return format(template, args);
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
