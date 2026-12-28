/// 이름 찾기(자산·분류·내용 자동완성이 함께 쓴다). 대소문자·띄어쓰기를 가리지 않고, 한글은 치는 도중의 글자
/// ("커피" 를 치다 만 "컾")와 초성("ㅋㅍ")으로도 찾는다.
library;

/// 겹받침·겹모음은 치는 순서대로 나눈다("닭" 을 치는 중인 "달" 이 "닭" 에 맞게).
const _initials = ['ㄱ', 'ㄲ', 'ㄴ', 'ㄷ', 'ㄸ', 'ㄹ', 'ㅁ', 'ㅂ', 'ㅃ', 'ㅅ', 'ㅆ', 'ㅇ', 'ㅈ', 'ㅉ', 'ㅊ', 'ㅋ', 'ㅌ', 'ㅍ', 'ㅎ'];
const _vowels = [
  'ㅏ', 'ㅐ', 'ㅑ', 'ㅒ', 'ㅓ', 'ㅔ', 'ㅕ', 'ㅖ', 'ㅗ', 'ㅗㅏ', 'ㅗㅐ', 'ㅗㅣ', 'ㅛ', 'ㅜ', 'ㅜㅓ', 'ㅜㅔ', 'ㅜㅣ', 'ㅠ', 'ㅡ', 'ㅡㅣ', 'ㅣ',
];
const _finals = [
  '', 'ㄱ', 'ㄲ', 'ㄱㅅ', 'ㄴ', 'ㄴㅈ', 'ㄴㅎ', 'ㄷ', 'ㄹ', 'ㄹㄱ', 'ㄹㅁ', 'ㄹㅂ', 'ㄹㅅ', 'ㄹㅌ', 'ㄹㅍ', 'ㄹㅎ', 'ㅁ', 'ㅂ', 'ㅂㅅ', 'ㅅ', 'ㅆ',
  'ㅇ', 'ㅈ', 'ㅊ', 'ㅋ', 'ㅌ', 'ㅍ', 'ㅎ',
];

/// 한 글자를 치는 순서의 낱자로. 한글이 아니면 소문자로만 바꾼다.
String _units(int code) {
  final s = code - 0xAC00;
  if (s < 0 || s > 11171) return String.fromCharCode(code).toLowerCase();
  return _initials[s ~/ 588] + _vowels[s % 588 ~/ 28] + _finals[s % 28];
}

bool _isSpace(int code) => code == 0x20 || code == 0xA0 || code == 0x3000 || (code >= 9 && code <= 13);

bool _isConsonant(int code) => code >= 0x3131 && code <= 0x314E;

/// [text] 에서 [query] 와 맞는 첫 자리(글자 위치, 끝은 포함하지 않음). 없거나 [query] 가 비었으면 null.
({int start, int end})? findMatch(String text, String query) {
  final wanted = [for (final c in query.codeUnits) if (!_isSpace(c)) c];
  if (wanted.isEmpty) return null;
  final chars = [for (var i = 0; i < text.length; i++) if (!_isSpace(text.codeUnitAt(i))) i];

  // 자음만 쳤으면 초성으로 찾는다.
  if (wanted.every(_isConsonant)) {
    for (var i = 0; i + wanted.length <= chars.length; i++) {
      var ok = true;
      for (var k = 0; ok && k < wanted.length; k++) {
        ok = _units(text.codeUnitAt(chars[i + k])).startsWith(String.fromCharCode(wanted[k]));
      }
      if (ok) return (start: chars[i], end: chars[i + wanted.length - 1] + 1);
    }
    return null;
  }

  final target = wanted.map(_units).join();
  for (var i = 0; i < chars.length; i++) {
    var typed = '';
    for (var k = i; k < chars.length; k++) {
      typed += _units(text.codeUnitAt(chars[k]));
      if (typed.length >= target.length) {
        if (typed.startsWith(target)) return (start: chars[i], end: chars[k] + 1);
        break;
      }
      if (!target.startsWith(typed)) break;
    }
  }
  return null;
}
