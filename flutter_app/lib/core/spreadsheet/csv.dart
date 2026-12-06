import 'dart:convert';
import 'dart:typed_data';

import '../decimal_text.dart';
import 'cp949_table.dart';

/// CSV 읽기·쓰기 (RFC 4180). Swift `CSV` 이식.
///
/// 읽기: UTF-8(BOM 유무), UTF-16(BOM), CP949/EUC-KR(국내 은행·카드사 내역) 자동 판별, 구분자 자동 판별.
/// 쓰기: 엑셀에서 한글이 깨지지 않도록 UTF-8 BOM, 줄바꿈은 CRLF.
abstract final class CSV {
  static String? decode(List<int> data) {
    if (data.length >= 3 && data[0] == 0xEF && data[1] == 0xBB && data[2] == 0xBF) {
      return _utf8(data.sublist(3));
    }
    if (data.length >= 2 && ((data[0] == 0xFF && data[1] == 0xFE) || (data[0] == 0xFE && data[1] == 0xFF))) {
      return _utf16(data);
    }
    final text = _utf8(data);
    if (text != null) return text;
    // CP949는 EUC-KR의 상위 집합이라 CP949 하나로 둘 다 읽는다.
    return _cp949(data);
  }

  static List<List<String>> parse(String text, {String? delimiter}) {
    var start = 0;
    if (text.startsWith('﻿')) start = 1;
    final delim = delimiter ?? _detectDelimiter(text, start);

    final rows = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    var inQuotes = false;
    var index = start;
    while (index < text.length) {
      final ch = text[index];
      if (inQuotes) {
        if (ch == '"') {
          if (index + 1 < text.length && text[index + 1] == '"') {
            field.write('"');
            index += 1;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(ch);
        }
      } else if (ch == '"' && field.isEmpty) {
        inQuotes = true;
      } else if (ch == delim) {
        row.add(field.toString());
        field.clear();
      } else if (_isNewline(ch)) {
        // "\r\n"은 줄바꿈 하나로 본다(Swift Character와 같게).
        if (ch == '\r' && index + 1 < text.length && text[index + 1] == '\n') index += 1;
        row.add(field.toString());
        rows.add(row);
        row = <String>[];
        field.clear();
      } else {
        field.write(ch);
      }
      index += 1;
    }
    if (field.isNotEmpty || row.isNotEmpty) {
      row.add(field.toString());
      rows.add(row);
    }
    return rows;
  }

  static Uint8List encode(List<List<String>> rows, {String delimiter = ',', bool includeBOM = true}) {
    final text = '${rows.map((row) => row.map((f) => _quoteIfNeeded(f, delimiter)).join(delimiter)).join('\r\n')}\r\n';
    return Uint8List.fromList([if (includeBOM) ...[0xEF, 0xBB, 0xBF], ...utf8.encode(text)]);
  }

  /// 내보내는 텍스트가 엑셀에서 수식으로 실행되지 않게 한다(CSV injection 방지).
  static String neutralizeFormula(String text) {
    if (text.isEmpty) return text;
    // Swift에서는 "\r\n"이 한 글자라 '\r'로 보지 않는다.
    if (text.startsWith('\r\n')) return text;
    final first = text[0];
    if ('=+@\t\r'.contains(first)) return "'$text";
    if (first == '-' && DecimalText.decode(text) == null) return "'$text";
    return text;
  }

  static String _quoteIfNeeded(String field, String delimiter) {
    final needsQuotes = field.contains(delimiter) ||
        field.contains('"') ||
        field.split('').any(_isNewline) ||
        (field.isNotEmpty && (_isWhitespace(field[0]) || _isWhitespace(field[field.length - 1])));
    if (!needsQuotes) return field;
    return '"${field.replaceAll('"', '""')}"';
  }

  static String _detectDelimiter(String text, int start) {
    final counts = <String, int>{',': 0, ';': 0, '\t': 0};
    var inQuotes = false;
    for (var i = start; i < text.length; i++) {
      final ch = text[i];
      if (ch == '"') inQuotes = !inQuotes;
      if (!inQuotes && _isNewline(ch)) break;
      if (!inQuotes && counts.containsKey(ch)) counts[ch] = counts[ch]! + 1;
    }
    var best = ',';
    var bestCount = 0;
    for (final entry in counts.entries) {
      if (entry.value > bestCount) {
        best = entry.key;
        bestCount = entry.value;
      }
    }
    return bestCount > 0 ? best : ',';
  }

  static bool _isNewline(String ch) =>
      ch == '\n' || ch == '\r' || ch == '\u000B' || ch == '\u000C' || ch == '\u0085' || ch == ' ' || ch == ' ';

  static final _whitespace = RegExp(r'^\s$', unicode: true);

  static bool _isWhitespace(String ch) => _whitespace.hasMatch(ch);

  static String? _utf8(List<int> bytes) {
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return null;
    }
  }

  static String? _utf16(List<int> bytes) {
    final bigEndian = bytes[0] == 0xFE;
    if (bytes.length.isOdd) return null;
    final units = <int>[];
    for (var i = 2; i + 1 < bytes.length; i += 2) {
      units.add(bigEndian ? (bytes[i] << 8) | bytes[i + 1] : (bytes[i + 1] << 8) | bytes[i]);
    }
    // 짝이 맞지 않는 서로게이트는 읽을 수 없는 것으로 본다.
    for (var i = 0; i < units.length; i++) {
      final u = units[i];
      if (u >= 0xD800 && u <= 0xDBFF) {
        if (i + 1 >= units.length || units[i + 1] < 0xDC00 || units[i + 1] > 0xDFFF) return null;
        i++;
      } else if (u >= 0xDC00 && u <= 0xDFFF) {
        return null;
      }
    }
    return String.fromCharCodes(units);
  }

  static String? _cp949(List<int> bytes) {
    final out = StringBuffer();
    var i = 0;
    while (i < bytes.length) {
      final b = bytes[i];
      if (b < 0x80) {
        out.writeCharCode(b);
        i += 1;
        continue;
      }
      if (b < cp949LeadMin || b > 0xFE || i + 1 >= bytes.length) return null;
      final t = bytes[i + 1];
      if (t < cp949TrailMin || t > 0xFE) return null;
      final code = cp949Table.codeUnitAt((b - cp949LeadMin) * cp949TrailCount + (t - cp949TrailMin));
      if (code == 0xFFFD) return null;
      out.writeCharCode(code);
      i += 2;
    }
    return out.toString();
  }
}
