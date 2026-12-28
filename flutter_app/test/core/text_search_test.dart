import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/core/text_search.dart';

void main() {
  (int, int)? at(String text, String query) => switch (findMatch(text, query)) { null => null, final m => (m.start, m.end) };

  test('치는 도중의 글자로도 찾는다', () {
    expect(at('커피', 'ㅋ'), (0, 1));
    expect(at('커피', '커'), (0, 1));
    expect(at('커피', '컾'), (0, 2)); // "커피" 를 치다 만 모양
    expect(at('오토트래커 거치대', '커'), (4, 5));
    expect(at('닭갈비', '달'), (0, 1));
    expect(at('과일', '고'), (0, 1));
    expect(at('커피', '코'), isNull);
    expect(at('커피', '커피숍'), isNull);
  });

  test('초성으로 찾는다', () {
    expect(at('기업은행 체크카드', 'ㅊㅋㅋㄷ'), (5, 9));
    expect(at('Techcombank 체크카드', 'ㅊㅋ'), (12, 14));
    expect(at('기업은행', 'ㅊㅋ'), isNull);
  });

  test('대소문자·띄어쓰기를 가리지 않는다', () {
    expect(at('Techcombank 체크카드 (VND)', 'techcom'), (0, 7));
    expect(at('SC은행 체크카드', '은행체크'), (2, 7));
    expect(at('Starbucks_VN (VND)', 'vn'), (10, 12));
    expect(at('커피', ''), isNull);
    expect(at('커피', '  '), isNull);
    expect(at('', '커'), isNull);
  });
}
