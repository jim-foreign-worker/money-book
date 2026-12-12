// Swift `Messages/CardMessageParser.swift` 이식.
import 'package:decimal/decimal.dart';

import '../currency_code.dart';
import '../local_day.dart';

/// [MessageDraft]의 종류. Swift `MessageDraft.Kind`.
enum MessageDraftKind {
  expense,
  income,

  /// 승인 취소(환불). 수입으로 기록한다.
  cancel,
}

/// 카드·은행 알림 문자 한 건에서 읽은 거래 초안.
class MessageDraft {
  const MessageDraft({
    required this.kind,
    required this.amount,
    required this.currency,
    this.day,
    this.merchant,
    this.issuer,
    this.cardDigits,
    this.original = '',
  });

  final MessageDraftKind kind;
  final Decimal amount;
  final CurrencyCode currency;
  final LocalDay? day;
  final String? merchant;

  /// "신한카드", "KB", "Techcombank" 등 보낸 곳.
  final String? issuer;

  /// 카드·계좌 끝자리(마스킹 제외 숫자).
  final String? cardDigits;

  /// 원문(메모에 남긴다).
  final String original;

  MessageDraft copyWith({
    MessageDraftKind? kind,
    Decimal? amount,
    CurrencyCode? currency,
    LocalDay? day,
    String? merchant,
    String? issuer,
    String? cardDigits,
    String? original,
  }) =>
      MessageDraft(
        kind: kind ?? this.kind,
        amount: amount ?? this.amount,
        currency: currency ?? this.currency,
        day: day ?? this.day,
        merchant: merchant ?? this.merchant,
        issuer: issuer ?? this.issuer,
        cardDigits: cardDigits ?? this.cardDigits,
        original: original ?? this.original,
      );

  @override
  bool operator ==(Object other) =>
      other is MessageDraft &&
      other.kind == kind &&
      other.amount == amount &&
      other.currency == currency &&
      other.day == day &&
      other.merchant == merchant &&
      other.issuer == issuer &&
      other.cardDigits == cardDigits &&
      other.original == original;

  @override
  int get hashCode => Object.hash(kind, amount, currency, day, merchant, issuer, cardDigits, original);

  @override
  String toString() =>
      'MessageDraft($kind, $amount $currency, day: $day, merchant: $merchant, issuer: $issuer, digits: $cardDigits)';
}

// MARK: - 문자열 도우미 (Swift Character 속성 흉내)

final _numberRune = RegExp(r'^\p{N}$', unicode: true);
final _hspaceRune = RegExp(r'^[\t\p{Zs}]$', unicode: true);
final _whitespaceRune = RegExp(r'^\s$', unicode: true);
final _punctuationRune = RegExp(r'^\p{P}$', unicode: true);

/// Swift `Character.isNumber`.
bool _isNumber(String ch) => _numberRune.hasMatch(ch);

/// 글자(코드 포인트) 단위로 나눈다.
List<String> _chars(String s) => s.runes.map(String.fromCharCode).toList();

/// 조건에 맞는 글자를 앞뒤에서 걷어낸다(Swift `trimmingCharacters(in:)`).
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

/// Swift `.whitespaces`(줄바꿈 제외 공백).
String _trimSpaces(String s) => _trimWhere(s, _hspaceRune.hasMatch);

/// Swift `.whitespacesAndNewlines`.
String _trimAll(String s) => _trimWhere(s, _whitespaceRune.hasMatch);

/// Swift `Decimal(string:)`: 앞쪽 숫자 부분만 읽는다(뒤의 글자는 무시).
Decimal? _decimal(String s) {
  final m = RegExp(r'^[+-]?\d+(\.\d+)?').firstMatch(s);
  return m == null ? null : Decimal.parse(m.group(0)!);
}

String _suffixChars(String s, int n) {
  final c = _chars(s);
  return c.length <= n ? s : c.sublist(c.length - n).join();
}

/// Swift `CharacterSet.newlines` 로 줄을 나눈다.
final _newlines = RegExp('[\n\r\u000B\u000C\u0085  ]');

/// 카드 승인·은행 입출금 알림 문자를 규칙으로 읽는다(AI 없음).
///
/// 지원: 국내 카드사 승인·취소 문자(여러 줄 / 한 줄), 국내 은행 입출금 문자, 베트남 은행 잔액 변동 문자(+/- VND).
/// 여러 문자를 한꺼번에 붙여 넣으면 `[Web발신]`이나 빈 줄을 기준으로 나눈다.
abstract final class CardMessageParser {
  /// 붙여 넣은 글을 문자 단위로 나눠 읽는다. 금액을 못 찾은 덩어리는 버린다.
  static List<MessageDraft> parseMany(String text, {required LocalDay today}) =>
      split(text).map((c) => parse(c, today: today)).whereType<MessageDraft>().toList();

  /// 문자 단위로 나눈다.
  static List<String> split(String text) {
    final normalized = text.replaceAll('\r\n', '\n');
    final chunks = <String>[];
    var current = <String>[];
    void flush() {
      final joined = _trimAll(current.join('\n'));
      if (joined.isNotEmpty) chunks.add(joined);
      current = [];
    }

    const marker = '[Web발신]';
    for (final line in normalized.split('\n')) {
      final trimmed = _trimSpaces(line);
      if (trimmed.isEmpty) {
        flush();
        continue;
      }
      if (trimmed.startsWith('[Web발신]') || trimmed.startsWith('[web발신]')) {
        flush();
        final rest = _trimSpaces(trimmed.substring(marker.length));
        if (rest.isNotEmpty) current.add(rest);
        continue;
      }
      current.add(trimmed);
    }
    flush();
    return chunks;
  }

  /// 빠른 입력줄에 붙여 넣은 글이 '알림 문자'인지("커피 4,000원" 같은 직접 입력과 구분).
  static bool looksLikeAlert(String text) {
    if (text.contains('\n')) return true;
    const markers = ['Web발신', '승인', '카드', '입금', '출금', '잔액', '누적', '일시불', 'SD:', 'ND:', 'TK '];
    if (markers.any(text.contains)) return true;
    return RegExp(r'[+-]\s*\d[\d.,]*\s*(?:VND|đ)').hasMatch(text);
  }

  static MessageDraft? parse(String message, {required LocalDay today}) {
    final original = _trimAll(message);
    final text = original.replaceAll('[Web발신]', '').replaceAll('￦', '₩');
    final lines = text.split(_newlines).map(_trimSpaces).where((l) => l.isNotEmpty).toList();
    if (lines.isEmpty) return null;
    final flat = lines.join(' ');

    final vnd = parseVND(flat, original: original, today: today);
    if (vnd != null) return vnd;

    final amount = findWonAmount(lines);
    if (amount == null) return null;
    final MessageDraftKind kind;
    if (flat.contains('취소')) {
      kind = MessageDraftKind.cancel;
    } else if (flat.contains('입금') && !flat.contains('출금')) {
      kind = MessageDraftKind.income;
    } else {
      kind = MessageDraftKind.expense;
    }

    final (issuer, digits) = findIssuer(lines);
    return MessageDraft(
      kind: kind,
      amount: amount,
      currency: CurrencyCode.krw,
      day: findKoreanDate(flat, today: today),
      merchant: findMerchant(lines, amount: amount),
      issuer: issuer,
      cardDigits: digits,
      original: original,
    );
  }

  // MARK: - 원화

  /// "12,000원", "₩12,000", 은행 문자의 '출금 12,000'. 누적·잔액·한도 금액은 건너뛴다.
  static Decimal? findWonAmount(List<String> lines) {
    const skip = ['누적', '잔액', '한도', '잔고', '포인트', '이용가능'];
    final pattern = RegExp(r'(?<sign>₩)?\s*(?<num>\d{1,3}(?:,\d{3})+|\d+)\s*(?<won>원)?');
    for (final line in lines) {
      for (final match in pattern.allMatches(line)) {
        if (match.namedGroup('sign') == null && match.namedGroup('won') == null) continue;
        final before = _suffixChars(line.substring(0, match.start), 6);
        if (skip.any(before.contains)) continue;
        final value = _decimal(match.namedGroup('num')!.replaceAll(',', ''));
        if (value != null && value > Decimal.zero) return value;
      }
    }
    // 은행 입출금: "출금" / "입금" 다음 숫자(원 표시 없음).
    final bank = RegExp(r'(?:출금|입금|이체)\s*(?<num>\d{1,3}(?:,\d{3})+|\d+)');
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      final match = bank.firstMatch(line);
      if (match != null) {
        final value = _decimal(match.namedGroup('num')!.replaceAll(',', ''));
        if (value != null && value > Decimal.zero) return value;
      }
      if ((line == '출금' || line == '입금') && index + 1 < lines.length) {
        final next = lines[index + 1].replaceAll(',', '');
        final value = _decimal(next);
        if (value != null && value > Decimal.zero) return value;
      }
    }
    return null;
  }

  /// "신한카드(1234)", "KB국민카드1*2*승인", "[KB]", "S카드(0*1*)" → (보낸 곳, 끝자리 숫자).
  static (String?, String?) findIssuer(List<String> lines) {
    final bracket = RegExp(r'\[(?<bank>[^\]]{1,12})\]');
    final named = RegExp(r'(?<name>[A-Za-z가-힣]{0,8}(?:카드|은행|뱅크|페이))');
    for (final line in lines.take(3)) {
      final b = bracket.firstMatch(line);
      if (b != null) {
        final bank = b.namedGroup('bank')!;
        if (!bank.contains('발신')) return (bank, _digitsAfter(line));
      }
      final n = named.firstMatch(line);
      if (n != null) return (n.namedGroup('name')!, _digitsAfter(line));
    }
    return (null, null);
  }

  /// 카드 번호 표시 "(1234)", "1*2*", "(0*1*)"에서 숫자만.
  static String? _digitsAfter(String line) {
    final match = RegExp(r'[(\s]?(?<mask>[\d*]{4})\)?').firstMatch(line);
    if (match == null) return null;
    final digits = _chars(match.namedGroup('mask')!).where(_isNumber).join();
    return digits.isEmpty ? null : digits;
  }

  /// "12/05 14:22", "12.05 14:22", "12월05일". 연도가 없으면 올해(미래면 작년).
  static LocalDay? findKoreanDate(String text, {required LocalDay today}) {
    int? month, day;
    final m1 = RegExp(r'(?:^|[^\d])(?<m>\d{1,2})[/.](?<d>\d{1,2})(?!\d)(?:\s+\d{1,2}:\d{2})?').firstMatch(text);
    if (m1 != null) {
      month = int.tryParse(m1.namedGroup('m')!);
      day = int.tryParse(m1.namedGroup('d')!);
    } else {
      final m2 = RegExp(r'(?<m>\d{1,2})월\s*(?<d>\d{1,2})일').firstMatch(text);
      if (m2 != null) {
        month = int.tryParse(m2.namedGroup('m')!);
        day = int.tryParse(m2.namedGroup('d')!);
      }
    }
    if (month == null || day == null) return null;
    final candidate = LocalDay.of(today.year, month, day);
    if (candidate == null) return null;
    return candidate > today ? LocalDay.of(today.year - 1, month, day) : candidate;
  }

  /// 가맹점: 금액·날짜·이름·누적이 아닌 줄 중 날짜 다음 줄을 우선, 한 줄 문자면 시간 뒤 글.
  static String? findMerchant(List<String> lines, {required Decimal amount}) {
    const noise = ['누적', '잔액', '승인', '일시불', '할부', '체크', '취소', '출금', '입금', '한도'];
    String? clean(String s) {
      var t = s;
      t = t.replaceAll(RegExp(r'누적.*$'), '');
      t = t.replaceAll(RegExp(r'잔액.*$'), '');
      t = t.replaceAll(RegExp(r'\s*(사용|결제|승인)$'), '');
      t = _trimWhere(t, (ch) => _hspaceRune.hasMatch(ch) || '|·-'.contains(ch));
      return t.isEmpty ? null : t;
    }

    final dateLike = RegExp(r'\d{1,2}[/.]\d{1,2}');
    bool isNoise(String s) {
      if (s.contains('원') && _chars(s).any(_isNumber)) return true;
      if (dateLike.hasMatch(s)) return true;
      if (s.contains('*') && s.runes.length <= 6) return true; // 홍*동
      if (RegExp(r'^[\d,]+$').hasMatch(s)) return true;
      if (s.contains('카드') || s.contains('은행') || RegExp(r'^\[.*\]').hasMatch(s)) return true;
      return noise.any(s.startsWith);
    }

    if (lines.length >= 3) {
      // 날짜 줄 다음의 첫 '의미 있는' 줄.
      final dateTime = RegExp(r'\d{1,2}[/.]\d{1,2}\s+\d{1,2}:\d{2}');
      final dateIndex = lines.indexWhere(dateTime.hasMatch);
      if (dateIndex >= 0) {
        final rest = clean(lines[dateIndex].replaceAll(RegExp(r'^.*\d{1,2}:\d{2}'), ''));
        if (rest != null && !isNoise(rest)) return rest;
        for (final line in lines.skip(dateIndex + 1)) {
          if (isNoise(line)) continue;
          final c = clean(line);
          if (c != null) return c;
        }
      }
      for (final line in lines.reversed) {
        if (isNoise(line)) continue;
        final c = clean(line);
        if (c != null) return c;
      }
      return null;
    }
    // 한 줄: "...12/05 14:22 스타벅스 누적..."
    final flat = lines.join(' ');
    final match = RegExp(r'\d{1,2}[/.]\d{1,2}\s+\d{1,2}:\d{2}\s+(?<rest>.+)$').firstMatch(flat);
    if (match != null) return clean(match.namedGroup('rest')!);
    return null;
  }

  // MARK: - 베트남 동

  static const _vndBanks = [
    'Techcombank', 'Vietcombank', 'VCB', 'TCB', 'BIDV', 'VPBank', 'MB', 'ACB', 'TPBank', 'Sacombank', 'Shinhan', 'Woori',
  ];

  /// Swift(ICU) `\b은행이름\b` 과 같게: 앞뒤가 유니코드 단어 글자(문자·결합 기호·숫자·_)가 아닐 때만 맞는다.
  /// Dart 의 `\b`는 ASCII 기준이라 직접 둘러보기로 쓴다.
  static final _vndBankPatterns = [
    for (final bank in _vndBanks)
      (
        bank,
        RegExp('(?<![\\p{L}\\p{M}\\p{N}\\p{Pc}])${RegExp.escape(bank)}(?![\\p{L}\\p{M}\\p{N}\\p{Pc}])',
            unicode: true, caseSensitive: false),
      ),
  ];

  /// "TK 1903xxxx5678: -59,000 VND lúc 05/12/26 14:22. SD: 1,000,000 VND. ND: STARBUCKS"
  /// "Tai khoan 1234 +2,000,000VND 05/12/2026 ... ND: luong"
  static MessageDraft? parseVND(String flat, {required String original, required LocalDay today}) {
    final match = RegExp(r'(?<sign>[+-])\s*(?<num>\d{1,3}(?:[.,]\d{3})+|\d+)\s*(?:VND|đ|VNĐ)').firstMatch(flat);
    if (match == null) return null;
    final digits = match.namedGroup('num')!.replaceAll(',', '').replaceAll('.', '');
    final amount = _decimal(digits);
    if (amount == null || amount <= Decimal.zero) return null;
    final kind = match.namedGroup('sign') == '+' ? MessageDraftKind.income : MessageDraftKind.expense;

    LocalDay? day;
    final d = RegExp(r'(?<d>\d{1,2})/(?<m>\d{1,2})/(?<y>\d{2,4})').firstMatch(flat);
    if (d != null) {
      final dd = int.tryParse(d.namedGroup('d')!), mm = int.tryParse(d.namedGroup('m')!);
      var yy = int.tryParse(d.namedGroup('y')!);
      if (dd != null && mm != null && yy != null) {
        if (yy < 100) yy += 2000;
        day = LocalDay.of(yy, mm, dd);
        if (day != null && day > today) day = null;
      }
    }
    String? merchant;
    final nd = RegExp(r'(?:ND|Nội dung|Noi dung|ND GD)\s*:\s*(?<text>.+)$').firstMatch(flat);
    if (nd != null) {
      merchant = _trimWhere(nd.namedGroup('text')!, (ch) => _hspaceRune.hasMatch(ch) || _punctuationRune.hasMatch(ch));
    }
    String? issuer;
    for (final (bank, pattern) in _vndBankPatterns) {
      if (pattern.hasMatch(flat)) {
        issuer = bank;
        break;
      }
    }
    String? account;
    final acc = RegExp(r'(?:TK|Tai khoan|Tài khoản)\s*(?<acc>[\dxX*]{4,})').firstMatch(flat);
    if (acc != null) account = _suffixChars(_chars(acc.namedGroup('acc')!).where(_isNumber).join(), 4);
    return MessageDraft(
      kind: kind,
      amount: amount,
      currency: CurrencyCode.vnd,
      day: day,
      merchant: merchant,
      issuer: issuer,
      cardDigits: account,
      original: original,
    );
  }
}

/// [QuickEntryParser.parse] 결과. Swift `QuickEntryParser.Result`.
class QuickEntryResult {
  const QuickEntryResult({required this.content, required this.amount, this.currency});

  final String content;
  final Decimal amount;
  final CurrencyCode? currency;

  @override
  bool operator ==(Object other) =>
      other is QuickEntryResult && other.content == content && other.amount == amount && other.currency == currency;

  @override
  int get hashCode => Object.hash(content, amount, currency);

  @override
  String toString() => 'QuickEntryResult($content, $amount, $currency)';
}

/// 빠른 입력: "커피 4,000원", "점심 12000", "택시 59.000đ", "4,500 김밥". 금액 하나 + 나머지는 내용.
abstract final class QuickEntryParser {
  static final _pattern = RegExp(
      r'(?<pre>[₩$€฿₽₺]|US\$|R\$|Rp\.?)?\s*(?<num>\d{1,3}(?:[,.]\d{3})+(?:[.,]\d{1,2})?|\d+(?:[.,]\d{1,2})?)\s*'
      // 화면 언어마다 입력 예시가 그 나라 돈이다(円·元·บาท). 韩元·ウォン·วอน 은 원화.
      r'(?<unit>(?:원|만원|천원|đ|VND|vnd|달러|원정|円|韩元|元|块|ウォン|บาท|วอน|€|₽|руб\.?|рублей|рубля|рубль|₺|TL|TRY|BRL|reais|real|rupiah|ribu)(?![A-Za-zА-Яа-я]))?');  // 단위 뒤에 글자가 이어지면(realmente) 단위가 아니다

  static QuickEntryResult? parse(String text) {
    final trimmed = _trimAll(text);
    // 원·đ·$ 같은 단위가 붙은 숫자를 먼저("9,000원 커피 2잔" → 9,000), 없으면 마지막 숫자.
    final matches = _pattern.allMatches(trimmed).where((m) => m.namedGroup('num')!.isNotEmpty).toList();
    if (matches.isEmpty) return null;
    final match = matches.lastWhere((m) => m.namedGroup('unit') != null || m.namedGroup('pre') != null,
        orElse: () => matches.last);
    var number = match.namedGroup('num')!;
    final unit = match.namedGroup('unit');
    final prefix = match.namedGroup('pre');
    final CurrencyCode? currency = switch (unit ?? prefix) {
      '원' || '만원' || '천원' || '원정' || '₩' => CurrencyCode.krw,
      'đ' || 'VND' || 'vnd' => CurrencyCode.vnd,
      '달러' || r'$' || r'US$' => CurrencyCode.usd,
      '€' => CurrencyCode.eur,
      '₽' || 'руб' || 'руб.' || 'рублей' || 'рубля' || 'рубль' => CurrencyCode.tryParse('RUB'),
      '₺' || 'TL' || 'TRY' => CurrencyCode.tryParse('TRY'),
      r'R$' || 'BRL' || 'reais' || 'real' => CurrencyCode.tryParse('BRL'),
      'Rp' || 'Rp.' || 'rupiah' || 'ribu' => CurrencyCode.tryParse('IDR'),
      '韩元' || 'ウォン' || 'วอน' => CurrencyCode.krw,
      '円' => CurrencyCode.jpy,
      '元' || '块' => CurrencyCode.tryParse('CNY'),
      'บาท' || '฿' => CurrencyCode.tryParse('THB'),
      _ => null,
    };
    // 1,000 / 1.000(VND 관례)은 천 단위 구분. 끝의 한두 자리는 소수: 12.50 · 3,50(유럽·남미 관례) · 1.234,56 · 1,234.56.
    if (RegExp(r'^\d{1,3}([.,]\d{3})+$').hasMatch(number)) {
      number = number.replaceAll(',', '').replaceAll('.', '');
    } else {
      final cents = RegExp(r'[.,](\d{1,2})$').firstMatch(number);
      number = cents == null
          ? number.replaceAll(RegExp(r'[.,]'), '')
          : '${number.substring(0, cents.start).replaceAll(RegExp(r'[.,]'), '')}.${cents.group(1)}';
    }
    var amount = _decimal(number);
    if (amount == null || amount <= Decimal.zero) return null;
    if (unit == '만원') amount *= Decimal.fromInt(10000);
    if (unit == '천원' || unit == 'ribu') amount *= Decimal.fromInt(1000);  // ribu: 인도네시아어 '천'(kopi 25 ribu)
    final removed = trimmed.substring(0, match.start) + trimmed.substring(match.end);
    final content = removed.split(RegExp(r'\s+', unicode: true)).where((w) => w.isNotEmpty).join(' ');
    return QuickEntryResult(content: content, amount: amount, currency: currency);
  }
}

/// [MessageAccountMatcher]가 고르는 계좌 후보. Swift `MessageAccountMatcher.Candidate`.
class MessageAccountCandidate {
  const MessageAccountCandidate({required this.id, required this.name, required this.currency, this.isCard = false});

  final String id;
  final String name;
  final CurrencyCode currency;

  /// 계좌 종류가 신용·체크카드인지.
  final bool isCard;

  bool get looksLikeCard => isCard || name.contains('카드') || name.toLowerCase().contains('card');
}

/// 문자의 보낸 곳·끝자리로 계좌를 고른다. 계좌 이름에 카드사 이름이나 끝자리 숫자가 들어 있으면 맞는 것으로 본다.
/// 카드 문자는 카드 계좌(종류가 카드이거나 이름에 '카드')에서만, 은행 문자는 카드가 아닌 계좌에서만 이름으로 찾는다
/// ('신한카드' 문자가 '신한은행' 계좌로 가지 않게).
abstract final class MessageAccountMatcher {
  /// 이름 비교에 쓰는 보낸 곳 핵심어의 최소 길이. 'S카드' → 's' 같은 한 글자는 아무 계좌에나 걸린다.
  static const minimumIssuerLength = 2;

  static String? match(MessageDraft draft, List<MessageAccountCandidate> accounts) {
    final sameCurrency = accounts.where((a) => a.currency == draft.currency).toList();
    String key(String s) => _chars(s.toLowerCase()).where((ch) => !_whitespaceRune.hasMatch(ch)).join();
    final digits = draft.cardDigits;
    if (digits != null && digits.runes.length >= 3) {
      for (final a in sameCurrency) {
        if (a.name.contains(digits)) return a.id;
      }
    }
    final issuer = draft.issuer;
    if (issuer != null) {
      final isCardIssuer = issuer.contains('카드') || issuer.toLowerCase().contains('card');
      final isBankIssuer = issuer.contains('은행') || issuer.contains('뱅크');
      final pool = sameCurrency.where((a) => isCardIssuer
          ? a.looksLikeCard
          : isBankIssuer
              ? !a.looksLikeCard
              : true);
      final core = key(issuer).replaceAll('카드', '').replaceAll('은행', '').replaceAll('뱅크', '');
      if (core.runes.length >= minimumIssuerLength) {
        for (final a in pool) {
          if (key(a.name).contains(core)) return a.id;
        }
      }
    }
    return sameCurrency.length == 1 ? sameCurrency.first.id : null;
  }
}
