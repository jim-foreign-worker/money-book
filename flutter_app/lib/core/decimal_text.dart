import 'package:decimal/decimal.dart';

/// 금액·환율을 문자열로 저장하고 읽는 규칙, 사람이 입력한 금액을 해석하는 규칙. Swift `DecimalText` 이식.
///
/// 저장소에는 금액을 Decimal 문자열("12345.67")로 둔다. double로 바꾸는 순간 오차가 생기므로
/// 계산은 처음부터 끝까지 Decimal로 한다.
abstract final class DecimalText {
  static final _storage = RegExp(r'^-?\d+(\.\d+)?$');

  /// 저장용 문자열 → Decimal. 저장 형식(부호, 숫자, 소수점 하나)이 아니면 null.
  static Decimal? decode(String? text) {
    final t = text?.trim();
    if (t == null || t.isEmpty || !_storage.hasMatch(t)) return null;
    return Decimal.parse(t);
  }

  /// Decimal → 저장용 문자열.
  static String encode(Decimal value) => value.toString();

  /// 사람이 입력했거나 엑셀·은행 내역에서 온 금액을 해석한다.
  ///
  /// - "1,234,567", "1.234.567"(베트남·유럽식 천 단위), "1.234,56"(유럽식 소수)
  /// - "₩12,000", "12,000원", "$1.50", "1,000 KRW", "(1,000)"(괄호는 음수), "−500"
  static Decimal? parseAmount(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return null;

    var negative = false;
    if (s.startsWith('(') && s.endsWith(')')) {
      negative = true;
      s = s.substring(1, s.length - 1);
    }
    s = s.replaceAll('−', '-');
    s = s.replaceAll(RegExp(r'[\s_₩$€¥£₫원A-Za-z]'), '');
    if (s.startsWith('+')) s = s.substring(1);
    if (s.startsWith('-')) {
      negative = !negative;
      s = s.substring(1);
    }
    if (s.contains('-')) return null;

    final hasComma = s.contains(',');
    final hasDot = s.contains('.');
    if (hasComma && hasDot) {
      if (s.lastIndexOf(',') > s.lastIndexOf('.')) {
        s = s.replaceAll('.', '').replaceAll(',', '.');
      } else {
        s = s.replaceAll(',', '');
      }
    } else if (hasComma) {
      if (RegExp(r'^\d{1,3}(,\d{3})+$').hasMatch(s)) {
        s = s.replaceAll(',', '');
      } else if (','.allMatches(s).length == 1) {
        s = s.replaceAll(',', '.');
      } else {
        return null;
      }
    } else if (hasDot && '.'.allMatches(s).length > 1) {
      if (!RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(s)) return null;
      s = s.replaceAll('.', '');
    }

    final value = decode(s);
    if (value == null) return null;
    return negative ? -value : value;
  }
}
