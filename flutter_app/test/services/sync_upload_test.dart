import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/services/sync_upload.dart';

void main() {
  test('올릴 때 0/1 은 참/거짓, 로그인 전 주인은 로그인한 사용자로', () {
    final row = serverRow({'is_hidden': 1, 'is_active': 0, 'owner_id': 'local', 'created_by': 'other', 'amount': '12.50', 'sort_order': 1},
        userId: 'u1', localUserId: 'local');
    expect(row, {'is_hidden': true, 'is_active': false, 'owner_id': 'u1', 'created_by': 'other', 'amount': '12.50', 'sort_order': 1});
  });

  test('권한·제약 위반은 버리고, 네트워크 등은 다시 시도', () {
    for (final code in ['42501', '23505', '22P02', 'P0001']) {
      expect(isRejectedByServer(code), isTrue, reason: code);
    }
    for (final code in [null, 'PGRST301', '08006', '57014']) {
      expect(isRejectedByServer(code), isFalse, reason: '$code');
    }
    expect(downloadOnlyTables, contains('household_members'));
  });
}
