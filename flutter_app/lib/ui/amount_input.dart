import 'package:decimal/decimal.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../core/decimal_text.dart';
import 'components.dart';

/// 금액 입력 칸의 천 단위·소수점 기호. 앱 언어를 따른다(한국어·영어 1,234.5 / 베트남어 1.234,5).
class AmountSeparators {
  const AmountSeparators({required this.group, required this.decimal});

  factory AmountSeparators.forLocale(String locale) {
    final symbols = NumberFormat.decimalPattern(locale).symbols;
    return AmountSeparators(group: symbols.GROUP_SEP, decimal: symbols.DECIMAL_SEP);
  }

  factory AmountSeparators.of(BuildContext context) => AmountSeparators.forLocale(localeOf(context));

  static const standard = AmountSeparators(group: ',', decimal: '.');

  final String group;
  final String decimal;

  /// 화면에 넣을 글자: 1234567.5 → "1,234,567.5" (베트남어 "1.234.567,5").
  String format(Decimal value) => _group(DecimalText.encode(value).replaceFirst('.', 'D'));

  /// 칸의 글자를 기계용 숫자 글자로: "1.234,5"(베트남어) → "1234.5". 비었거나 숫자가 없으면 ''.
  String normalize(String text) {
    final buf = StringBuffer();
    var seenDecimal = false;
    for (final ch in text.trim().split('')) {
      if (_isDigit(ch)) {
        buf.write(ch);
      } else if (ch == decimal && !seenDecimal) {
        seenDecimal = true;
        buf.write('.');
      } else if ((ch == '-' || ch == '−') && buf.isEmpty) {
        buf.write('-');
      }
    }
    final s = buf.toString();
    return s == '-' || s == '.' ? '' : s;
  }

  /// 칸의 글자를 숫자로(형식이 틀리면 null).
  Decimal? parse(String text) {
    final s = normalize(text);
    return s.isEmpty ? null : DecimalText.parseAmount(s);
  }

  /// "D" 를 소수점 자리로 쓰는 기계용 글자("-1234D5")를 묶음 기호를 넣어 화면 글자로.
  String _group(String raw) {
    final negative = raw.startsWith('-');
    final body = negative ? raw.substring(1) : raw;
    final at = body.indexOf('D');
    final whole = at < 0 ? body : body.substring(0, at);
    final buf = StringBuffer(negative ? '-' : '');
    for (var i = 0; i < whole.length; i++) {
      if (i > 0 && (whole.length - i) % 3 == 0) buf.write(group);
      buf.write(whole[i]);
    }
    if (at >= 0) buf.write('$decimal${body.substring(at + 1)}');
    return buf.toString();
  }

  static bool _isDigit(String ch) => ch.codeUnitAt(0) >= 0x30 && ch.codeUnitAt(0) <= 0x39;
}

/// 금액 칸에 천 단위 기호를 넣어 준다. 묶음 기호는 앱이 넣으므로, 사용자가 방금 친 '.' 이나 ',' 는 소수점으로 본다
/// (휴대폰 키패드가 앱 언어와 다른 소수점을 보여 줘도 된다). 붙여 넣은 글자에서는 앱 언어의 기호 뜻을 따른다.
class AmountInputFormatter extends TextInputFormatter {
  AmountInputFormatter(this.separators, {this.allowNegative = false});

  final AmountSeparators separators;
  final bool allowNegative;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final text = newValue.text;
    final cursor = newValue.selection.isValid ? newValue.selection.end.clamp(0, text.length) : text.length;
    final typed = newValue.selection.isCollapsed && text.length == oldValue.text.length + 1 ? cursor - 1 : -1;

    // 기계용 글자로 줄인다: 숫자, 맨 앞 '-', 소수점은 'D' 하나. 커서 앞에 남는 글자 수를 센다.
    final raw = StringBuffer();
    var kept = 0;
    var seenDecimal = false;
    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      String? out;
      if (AmountSeparators._isDigit(ch)) {
        out = ch;
      } else if (!seenDecimal && (ch == separators.decimal || (i == typed && (ch == '.' || ch == ',')))) {
        seenDecimal = true;
        out = 'D';
      } else if (allowNegative && (ch == '-' || ch == '−') && raw.isEmpty) {
        out = '-';
      }
      if (out == null) continue;
      raw.write(out);
      if (i < cursor) kept++;
    }
    var s = raw.toString();
    // 소수점으로 시작하면 0 을 붙인다(".5" → "0.5").
    if (s.startsWith('D') || s.startsWith('-D')) {
      s = s.replaceFirst('D', '0D');
      if (kept > (s.startsWith('-') ? 1 : 0)) kept++;
    }
    final formatted = separators._group(s);

    // 같은 수의 기계용 글자 뒤에 커서를 둔다.
    var offset = 0, count = 0;
    while (offset < formatted.length && count < kept) {
      if (formatted[offset] != separators.group) count++;
      offset++;
    }
    return TextEditingValue(text: formatted, selection: TextSelection.collapsed(offset: offset));
  }
}
