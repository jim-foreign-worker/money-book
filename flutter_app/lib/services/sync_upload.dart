// 기기 DB 의 변경을 서버(Supabase) 행으로 바꾼다. PowerSync 연결(cloud.dart)이 쓴다.

/// 기기 DB 는 참/거짓을 0/1 로 저장한다. 서버에서는 boolean.
const _boolColumns = {'is_hidden', 'is_active', 'is_receipt'};

/// 로그인 전에 만든 행의 주인·작성자('local')는 올릴 때 로그인한 사용자로 바꾼다.
const _userColumns = {'owner_id', 'created_by'};

/// 서버에 올리지 않는 표: 서버가 관리하고 기기는 받기만 한다.
const downloadOnlyTables = {'household_members'};

Map<String, Object?> serverRow(Map<String, Object?> data, {required String userId, required String localUserId}) => {
      for (final MapEntry(:key, :value) in data.entries)
        key: switch (key) {
          _ when _boolColumns.contains(key) && value is num => value != 0,
          _ when _userColumns.contains(key) && value == localUserId => userId,
          _ => value,
        },
    };

/// 서버가 거부한 변경(권한·제약 위반)인가. 다시 보내도 같으므로 버린다. 서버 값이 다시 내려와 기기 값이 되돌아간다.
/// 22xxx 잘못된 값, 23xxx 제약 위반, 42501 권한(RLS), P0001 트리거가 막음.
bool isRejectedByServer(String? code) =>
    code != null && (code.startsWith('22') || code.startsWith('23') || code == '42501' || code == 'P0001');
