import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/app/app_settings.dart';
import 'package:money_book/l10n/tr.dart';

/// assets/i18n/strings.json 은 한국어 원문이 키, 나머지 언어가 칸이다. 빠진 칸·깨진 자리표시자를 잡는다.
void main() {
  final table = (jsonDecode(File('assets/i18n/strings.json').readAsStringSync()) as Map<String, dynamic>)
      .map((k, v) => MapEntry(k, (v as Map<String, dynamic>).cast<String, String>()));
  final others = Tr.languages.where((l) => l != 'ko').toList();
  final placeholder = RegExp(r'%(?:\d+\$)?(?:@|lld|d|s)|\$\{\w+\}');
  List<String> marks(String s) => placeholder.allMatches(s).map((m) => m.group(0)!).toList()..sort();

  test('앱 언어 목록과 번역 칸이 같다', () {
    expect({for (final l in AppLanguage.values) if (l != AppLanguage.system) l.name}, Tr.languages);
  });

  test('모든 문구에 모든 언어가 있다', () {
    final missing = [
      for (final e in table.entries)
        for (final l in others)
          if ((e.value[l] ?? '').trim().isEmpty) '$l: ${e.key}'
    ];
    expect(missing, isEmpty);
  });

  test('자리표시자가 원문과 같다', () {
    final broken = [
      for (final e in table.entries)
        for (final l in others)
          if (e.value[l] != null && !_same(marks(e.key), marks(e.value[l]!))) '$l: ${e.key} → ${e.value[l]}'
    ];
    expect(broken, isEmpty);
  });

  test('단수형 칸(en#one 등)은 있는 언어에만, 자리표시자가 같다', () {
    final bad = [
      for (final e in table.entries)
        for (final c in e.value.entries)
          if (c.key.contains('#'))
            if (c.key.split('#').last != 'one' || !others.contains(c.key.split('#').first) ||
                !_same(marks(e.key), marks(c.value)))
              '${c.key}: ${e.key} → ${c.value}'
    ];
    expect(bad, isEmpty);
  });

  test('%lld 가 1이면 단수형, 그 밖에는 기본 칸을 쓴다', () {
    Tr.setTable({
      '%lld건': {'en': '%lld items', 'en#one': '%lld item', 'fr': '%lld éléments', 'fr#one': '%lld élément', 'ru': '%lld шт.'},
      '%@ · %lld건': {'en': '%@ · %lld transactions', 'en#one': '%@ · %lld transaction'},
    });
    expect(Tr.translate('en', '%lld건', [1]), '1 item');
    expect(Tr.translate('en', '%lld건', [0]), '0 items');
    expect(Tr.translate('en', '%lld건', [2]), '2 items');
    expect(Tr.translate('fr', '%lld건', [0]), '0 élément');
    expect(Tr.translate('ru', '%lld건', [1]), '1 шт.');
    expect(Tr.translate('es', '%lld건', [1]), '1 item'); // 스페인어 칸이 없으면 영어로, 단수형도 영어 것
    expect(Tr.translate('en', '%@ · %lld건', ['Mar', 1]), 'Mar · 1 transaction');
    expect(Tr.translate('ko', '%lld건', [1]), '1건');
  });
}

/// 번호 없는 %@ 와 번호 있는 %1$@ 는 같은 값으로 본다(어순 때문에 번호를 붙여도 된다).
bool _same(List<String> a, List<String> b) {
  String norm(String m) => m.replaceAll(RegExp(r'\d+\$'), '');
  final x = a.map(norm).toList()..sort();
  final y = b.map(norm).toList()..sort();
  return x.join('|') == y.join('|');
}
