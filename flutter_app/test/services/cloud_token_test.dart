import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/services/cloud.dart';

/// PowerSync 에 넘길 로그인 토큰: 곧 만료될 토큰은 새로 받은 뒤 넘긴다(옛 토큰을 넘기면 받기가 끊긴 채로 남았다).
void main() {
  final now = DateTime.utc(2026, 12, 7, 12);

  test('만료됐거나 1분 안에 만료되면 새로 받는다', () {
    expect(tokenNeedsRefresh(now.subtract(const Duration(seconds: 1)), now), isTrue);
    expect(tokenNeedsRefresh(now.add(const Duration(seconds: 30)), now), isTrue);
  });

  test('넉넉히 남았거나 만료 시각을 모르면 그대로 쓴다', () {
    expect(tokenNeedsRefresh(now.add(const Duration(minutes: 30)), now), isFalse);
    expect(tokenNeedsRefresh(null, now), isFalse);
  });
}
