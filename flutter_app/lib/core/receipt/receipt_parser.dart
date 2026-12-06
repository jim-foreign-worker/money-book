// Swift `Receipt/ReceiptParser.swift` 이식.
import 'dart:math' as math;

import 'package:decimal/decimal.dart';

import '../currency_code.dart';
import '../decimal_text.dart';
import '../local_day.dart';

/// [ReceiptDraft.amount]를 어디서 찾았는지. Swift `ReceiptDraft.AmountSource`.
enum ReceiptAmountSource {
  /// '합계·결제금액' 같은 항목 옆의 금액.
  totalKeyword,

  /// 합계 항목을 못 찾아 영수증에서 가장 큰 금액을 넣었다(확인 필요).
  largestAmount,
}

/// 영수증에서 뽑아낸 거래 초안. 저장 전에 사용자가 확인·수정한다.
class ReceiptDraft {
  const ReceiptDraft({this.day, this.amount, this.amountSource, this.currency, this.merchant});

  final LocalDay? day;
  final Decimal? amount;
  final ReceiptAmountSource? amountSource;
  final CurrencyCode? currency;
  final String? merchant;

  @override
  bool operator ==(Object other) =>
      other is ReceiptDraft &&
      other.day == day &&
      other.amount == amount &&
      other.amountSource == amountSource &&
      other.currency == currency &&
      other.merchant == merchant;

  @override
  int get hashCode => Object.hash(day, amount, amountSource, currency, merchant);

  @override
  String toString() => 'ReceiptDraft(day: $day, amount: $amount ($amountSource), $currency, merchant: $merchant)';
}

/// 줄에서 찾은 금액 후보. Swift `ReceiptParser.AmountToken`.
class ReceiptAmountToken {
  const ReceiptAmountToken({
    required this.value,
    required this.hasSeparator,
    required this.hasCurrencyMark,
    required this.integerDigits,
  });

  final Decimal value;
  final bool hasSeparator;
  final bool hasCurrencyMark;
  final int integerDigits;

  @override
  bool operator ==(Object other) =>
      other is ReceiptAmountToken &&
      other.value == value &&
      other.hasSeparator == hasSeparator &&
      other.hasCurrencyMark == hasCurrencyMark &&
      other.integerDigits == integerDigits;

  @override
  int get hashCode => Object.hash(value, hasSeparator, hasCurrencyMark, integerDigits);

  @override
  String toString() => 'ReceiptAmountToken($value, sep: $hasSeparator, mark: $hasCurrencyMark, int: $integerDigits)';
}

// MARK: - 문자열 도우미 (Swift Character 속성 흉내)

final _numberRune = RegExp(r'^\p{N}$', unicode: true);
final _letterRune = RegExp(r'^\p{L}$', unicode: true);
final _whitespaceRune = RegExp(r'^\s$', unicode: true);
final _hspaceRune = RegExp(r'^[\t\p{Zs}]$', unicode: true);

List<String> _chars(String s) => s.runes.map(String.fromCharCode).toList();
bool _isNumber(String ch) => _numberRune.hasMatch(ch);
bool _isLetter(String ch) => _letterRune.hasMatch(ch);
bool _isAsciiDigit(String ch) => ch.length == 1 && ch.codeUnitAt(0) >= 0x30 && ch.codeUnitAt(0) <= 0x39;

String _trimWhere(String s, bool Function(String ch) test) {
  final c = _chars(s);
  var start = 0, end = c.length;
  while (start < end && test(c[start])) {
    start++;
  }
  while (end > start && test(c[end - 1])) {
    end--;
  }
  return c.sublist(start, end).join();
}

String _prefixChars(String s, int n) {
  final c = _chars(s);
  return c.length <= n ? s : c.sublist(0, n).join();
}

/// 발음 기호를 뗀 기본 글자(소문자 기준). Swift `folding(options: .diacriticInsensitive)` 대신 쓴다.
/// 베트남어(성조·ơ·ư·ă·â·ê·ô)와 라틴 확장 문자를 다룬다. 한글 등 다른 글자는 그대로 둔다.
const _foldGroups = {
  'a': 'àáâãäåāăąǎạảấầẩẫậắằẳẵặ',
  'c': 'çćĉċč',
  'e': 'èéêëēĕėęěẹẻẽếềểễệ',
  'g': 'ĝğġģ',
  'h': 'ĥ',
  'i': 'ìíîïĩīĭįǐỉị',
  'j': 'ĵ',
  'k': 'ķ',
  'l': 'ĺļľ',
  'n': 'ñńņňǹ',
  'o': 'òóôõöōŏőǒọỏốồổỗộơớờởỡợ',
  'r': 'ŕŗř',
  's': 'śŝşšș',
  't': 'ţťț',
  'u': 'ùúûüũūŭůűųǔụủưứừửữự',
  'w': 'ŵẁẃẅ',
  'y': 'ýÿŷỳỵỷỹ',
  'z': 'źżž',
};

final Map<String, String> _foldMap = {
  for (final e in _foldGroups.entries)
    for (final ch in _chars(e.value)) ch: e.key,
};

/// 결합 발음 기호(NFD 로 들어온 글자 대비).
final _combiningMarks = RegExp('[̀-ͯ]');

/// OCR로 읽은 영수증 줄에서 날짜·금액·통화·가게 이름을 규칙으로 찾는다(AI 없음).
///
/// 줄은 위에서 아래 순서이고, 같은 높이의 글자(예: "합계 ...... 14,000")는 한 줄로 합쳐져 있어야 한다.
abstract final class ReceiptParser {
  static ReceiptDraft parse(List<String> rawLines, {required LocalDay today}) {
    final lines = rawLines.map(normalize).where((l) => l.isNotEmpty).toList();
    final currency = detectCurrency(lines);
    final day = findDate(lines, currency: currency, today: today);
    Decimal? amount;
    ReceiptAmountSource? source;
    final total = findTotal(lines);
    if (total != null) {
      amount = total;
      source = ReceiptAmountSource.totalKeyword;
    } else {
      final largest = findLargestAmount(lines);
      if (largest != null) {
        amount = largest;
        source = ReceiptAmountSource.largestAmount;
      }
    }
    return ReceiptDraft(
      day: day,
      amount: amount,
      amountSource: source,
      currency: currency,
      merchant: findMerchant(lines),
    );
  }

  // MARK: - 줄 정리

  static String normalize(String line) {
    var s = line.replaceAll('：', ':').replaceAll('￦', '₩');
    s = s.split(RegExp(r'\s+', unicode: true)).where((w) => w.isNotEmpty).join(' ');
    return _trimWhere(s, _hspaceRune.hasMatch);
  }

  /// 비교용 키: 공백 제거, 대문자, 베트남어 성조 등 발음 기호 제거.
  static String key(String line) {
    final lowered = line.replaceAll('đ', 'd').replaceAll('Đ', 'D').toLowerCase();
    final folded = _chars(lowered).map((ch) => _foldMap[ch] ?? ch).join().replaceAll(_combiningMarks, '');
    return _chars(folded.toUpperCase()).where((ch) => !_whitespaceRune.hasMatch(ch)).join();
  }

  // MARK: - 금액

  /// 우선순위가 높은(숫자가 작은) 순서. 영수증에는 합계·결제금액이 여러 번 나오므로 마지막 결제 금액을 고른다.
  static const List<(String, int)> _totalKeywords = [
    ('받을금액', 0), ('결제금액', 0), ('승인금액', 0), ('결제요청금액', 0), ('청구금액', 0),
    ('AMOUNTDUE', 0), ('GRANDTOTAL', 0), ('TONGTHANHTOAN', 0), ('THANHTOAN', 0),
    ('합계금액', 1), ('총합계', 1), ('총금액', 1), ('총액', 1), ('판매합계', 1),
    ('TONGCONG', 1), ('TONGTIEN', 1), ('TOTAL', 1),
    ('합계', 2), ('계', 9),
    ('소계', 3), ('SUBTOTAL', 3), ('TAMTINH', 3),
  ];

  /// 합계처럼 보여도 결제 금액이 아닌 줄(세금, 받은 돈, 거스름돈, 할인 등).
  static const _excludedKeywords = [
    '부가세', '과세', '면세', '공급가', '세액', '거스름', '잔돈', '받은금액', '받은돈', '할인', '포인트', '적립',
    'VAT', 'TAX', 'CHANGE', 'CASH', 'TIENTHUA', 'KHACHDUA', 'TIENKHACH', 'THUE', 'GIAMGIA', 'DISCOUNT',
  ];

  static int? totalPriority(String line) {
    final k = key(line);
    if (_excludedKeywords.any(k.contains) && !k.contains('포함') && !k.contains('INCL')) {
      return null;
    }
    int? best;
    for (final (keyword, priority) in _totalKeywords) {
      if (keyword == '계') continue; // '계'는 너무 짧아 단독 사용하지 않는다
      if (keyword == 'TOTAL' && k.contains('SUBTOTAL')) continue;
      if (k.contains(keyword)) best = math.min(best ?? priority, priority);
    }
    return best;
  }

  static Decimal? findTotal(List<String> lines) {
    (int, int, Decimal)? best;
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      final priority = totalPriority(line);
      if (priority == null) continue;
      final tokens = amountTokens(line);
      var amount = tokens.isEmpty ? null : tokens.last.value;
      // 항목 이름과 금액이 다음 줄로 나뉜 영수증: 다음 줄이 금액만 있을 때만 쓴다.
      if (amount == null && index + 1 < lines.length && isAmountOnly(lines[index + 1])) {
        final next = amountTokens(lines[index + 1]);
        amount = next.isEmpty ? null : next.last.value;
      }
      if (amount == null || amount <= Decimal.zero) continue;
      if (best == null || priority < best.$1 || (priority == best.$1 && index > best.$2)) {
        best = (priority, index, amount);
      }
    }
    return best?.$3;
  }

  static Decimal? findLargestAmount(List<String> lines) {
    final candidates = lines
        .where((line) => !_excludedKeywords.any(key(line).contains))
        .expand(amountTokens)
        .toList();
    final strong = candidates.where((t) => t.hasSeparator || t.hasCurrencyMark).toList();
    final pool = strong.isEmpty ? candidates.where((t) => t.integerDigits >= 3).toList() : strong;
    if (pool.isEmpty) return null;
    return pool.map((t) => t.value).reduce((a, b) => b > a ? b : a);
  }

  /// 줄에서 금액처럼 보이는 숫자들. 날짜·시각·전화번호·사업자번호는 먼저 지운다.
  static List<ReceiptAmountToken> amountTokens(String line) {
    var s = line;
    s = s.replaceAll(RegExp(r'\d{4}\s*년\s*\d{1,2}\s*월\s*\d{1,2}\s*일'), ' ');
    s = s.replaceAll(RegExp(r'\d{2,4}[./-]\d{1,2}[./-]\d{1,4}'), ' ');
    s = s.replaceAll(RegExp(r'\d{1,2}:\d{2}(:\d{2})?'), ' ');
    s = s.replaceAll(RegExp(r'\d{2,6}(-[\d*]{2,6})+'), ' ');

    final tokens = <ReceiptAmountToken>[];
    final chars = _chars(s);
    var i = 0;
    while (i < chars.length) {
      if (!_isAsciiDigit(chars[i])) {
        i++;
        continue;
      }
      var j = i;
      while (j < chars.length && (_isAsciiDigit(chars[j]) || chars[j] == ',' || chars[j] == '.')) {
        j++;
      }
      var run = chars.sublist(i, j).join();
      while (run.endsWith(',') || run.endsWith('.')) {
        run = run.substring(0, run.length - 1);
      }

      final before = i > 0 ? chars.sublist(math.max(0, i - 2), i).join() : '';
      final after = chars.sublist(j, math.min(chars.length, j + 2)).join();
      final negative = before.endsWith('-');
      final mark = _chars('₩\$€¥£').any(before.contains) ||
          after.startsWith('원') ||
          after.startsWith('₫') ||
          after.startsWith('đ') ||
          after.startsWith('Đ') ||
          _trimWhere(after, _hspaceRune.hasMatch).startsWith('원');

      if (!negative) {
        final token = parseToken(run, hasCurrencyMark: mark);
        if (token != null) tokens.add(token);
      }
      i = j;
    }
    return tokens;
  }

  static ReceiptAmountToken? parseToken(String run, {required bool hasCurrencyMark}) {
    String text;
    var separator = false;
    final decimalSep = RegExp(r'^(\d{1,3}(?:[.,]\d{3})+)[.,](\d{1,2})$').firstMatch(run);
    if (RegExp(r'^\d{1,3}([.,]\d{3})+$').hasMatch(run)) {
      // 12,000 / 110.000(베트남) → 천 단위 구분
      text = _chars(run).where(_isNumber).join();
      separator = true;
    } else if (decimalSep != null) {
      text = '${_chars(decimalSep.group(1)!).where(_isNumber).join()}.${decimalSep.group(2)}';
      separator = true;
    } else if (RegExp(r'^\d+([.,]\d{1,2})?$').hasMatch(run)) {
      text = run.replaceAll(',', '.');
    } else {
      return null;
    }
    final integerDigits = text.split('.').first.length;
    final value = integerDigits <= 9 ? DecimalText.decode(text) : null;
    if (value == null) return null;
    return ReceiptAmountToken(
        value: value, hasSeparator: separator, hasCurrencyMark: hasCurrencyMark, integerDigits: integerDigits);
  }

  /// 금액 하나만 있는 줄인지("52,300원", "$4.75", "110.000 đ").
  static bool isAmountOnly(String line) {
    final rest = _chars(line).where((ch) => !(_isNumber(ch) || ',. ₩\$€¥£₫đĐ원'.contains(ch))).length;
    return rest <= 3 && amountTokens(line).length == 1;
  }

  // MARK: - 통화

  static CurrencyCode? detectCurrency(List<String> lines) {
    final text = lines.join('\n');
    final keys = lines.map(key).join('\n');
    // 같은 점수면 먼저 점수를 받은 통화(Swift 는 Dictionary 순서라 정해지지 않음).
    final scores = <CurrencyCode, int>{};
    void add(CurrencyCode code, int points) => scores[code] = (scores[code] ?? 0) + points;

    if (text.contains('₩')) add(CurrencyCode.krw, 3);
    if (RegExp(r'\d\s*원').hasMatch(text)) add(CurrencyCode.krw, 3);
    if (lines.any((line) => ['합계', '결제금액', '받을금액', '부가세', '사업자'].any(line.contains))) add(CurrencyCode.krw, 1);

    if (text.contains('₫') || keys.contains('VND')) add(CurrencyCode.vnd, 3);
    if (RegExp(r'\d\s*[đĐ](?![A-Za-z])').hasMatch(text)) add(CurrencyCode.vnd, 3);
    if (['TONGCONG', 'TONGTIEN', 'THANHTOAN', 'HOADON', 'TIENTHUA'].any(keys.contains)) add(CurrencyCode.vnd, 1);

    if (text.contains(r'$') || keys.contains('USD')) add(CurrencyCode.usd, 3);
    if (text.contains('€') || keys.contains('EUR')) add(CurrencyCode.eur, 3);
    if (text.contains('¥') || text.contains('円') || keys.contains('JPY')) add(CurrencyCode.jpy, 3);

    MapEntry<CurrencyCode, int>? best;
    for (final e in scores.entries) {
      if (best == null || e.value > best.value) best = e;
    }
    return best?.key;
  }

  // MARK: - 날짜

  static const _dateKeywords = ['일시', '일자', '날짜', '거래일', '승인일', '판매일', 'DATE', 'NGAY'];

  static LocalDay? findDate(List<String> lines, {CurrencyCode? currency, required LocalDay today}) {
    LocalDay? first;
    for (final line in lines) {
      final day = date(line, currency: currency);
      if (day == null || day > today.addingDays(1) || day < today.addingDays(-3650)) continue;
      if (_dateKeywords.any(key(line).contains)) return day;
      first ??= day;
    }
    return first;
  }

  static LocalDay? date(String line, {CurrencyCode? currency}) {
    final m1 = RegExp(r'(\d{4})\s*[./년-]\s*(\d{1,2})\s*[./월-]\s*(\d{1,2})').firstMatch(line);
    if (m1 != null) {
      final day = LocalDay.of(int.parse(m1.group(1)!), int.parse(m1.group(2)!), int.parse(m1.group(3)!));
      if (day != null) return day;
    }
    final m2 = RegExp(r'(\d{1,2})[./-](\d{1,2})[./-](\d{4})').firstMatch(line);
    if (m2 != null && !_precededByDigit(line, m2.start)) {
      final a = int.parse(m2.group(1)!), b = int.parse(m2.group(2)!), y = int.parse(m2.group(3)!);
      final monthFirst = currency == CurrencyCode.usd;
      final primary = monthFirst ? LocalDay.of(y, a, b) : LocalDay.of(y, b, a);
      return primary ?? (monthFirst ? LocalDay.of(y, b, a) : LocalDay.of(y, a, b));
    }
    // 국내 영수증에 흔한 24-11-02, 24/11/02
    final m3 = RegExp(r'(\d{2})[./-](\d{2})[./-](\d{2})(?!\d)').firstMatch(line);
    if (m3 != null && !_precededByDigit(line, m3.start)) {
      return LocalDay.of(2000 + int.parse(m3.group(1)!), int.parse(m3.group(2)!), int.parse(m3.group(3)!));
    }
    if (_dateKeywords.any(key(line).contains)) {
      final m4 = RegExp(r'(20\d{2})(\d{2})(\d{2})(?!\d)').firstMatch(line);
      if (m4 != null && !_precededByDigit(line, m4.start)) {
        return LocalDay.of(int.parse(m4.group(1)!), int.parse(m4.group(2)!), int.parse(m4.group(3)!));
      }
    }
    return null;
  }

  static bool _precededByDigit(String line, int start) {
    if (start <= 0) return false;
    final before = _chars(line.substring(0, start));
    return before.isNotEmpty && _isNumber(before.last);
  }

  // MARK: - 가게 이름

  static const _merchantLabels = ['상호명', '상호', '가맹점명', '가맹점', '매장명', '점포명', 'STORE', 'MERCHANT', 'TENCUAHANG'];
  static const _headerWords = [
    '영수증', '매출전표', '고객용', '카드전표', '가맹점용', 'RECEIPT', 'INVOICE', 'HOADON', 'PHIEU', 'WELCOME', '감사합니다',
  ];
  static const _infoWords = [
    '사업자', 'TEL', '전화', '주소', '대표', 'MST', 'D/C', 'DIACHI', 'SDT', 'DT:', 'HOTLINE', 'WWW', 'HTTP',
  ];

  static String? findMerchant(List<String> lines) {
    for (final line in lines) {
      final k = key(line);
      final label = _merchantLabels.where(k.startsWith).firstOrNull;
      if (label == null) continue;
      var value = line;
      final colon = line.indexOf(':');
      if (colon >= 0) {
        value = line.substring(colon + 1);
      } else if (label.codeUnitAt(0) > 0x7F && line.contains(label)) {
        value = line.substring(line.indexOf(label) + label.length);
      }
      value = _trimWhere(value, _hspaceRune.hasMatch);
      if (_chars(value).any(_isLetter)) return _prefixChars(value, 40);
    }
    for (final line in lines.take(6)) {
      final k = key(line);
      if (_headerWords.any(k.contains) || _infoWords.any(k.contains)) continue;
      if (date(line) != null) continue;
      final chars = _chars(line);
      final letters = chars.where(_isLetter).length;
      final digits = chars.where(_isNumber).length;
      if (letters < 2 || letters <= digits) continue;
      return _prefixChars(_trimWhere(line, '[]()* '.contains), 40);
    }
    return null;
  }
}
