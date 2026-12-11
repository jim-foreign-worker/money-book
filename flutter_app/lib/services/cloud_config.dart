/// 서버 주소·키는 저장소에 넣지 않고 빌드할 때 넣는다(docs/SERVER_SETUP.md).
///
///     tool/env.sh dev run      # cloud.dev.json (개발 서버)
///     tool/env.sh prod run     # cloud.prod.json (운영 서버)
///
/// 셋 중 하나라도 비면 로그인·동기화 없이 기기 안에서만 쓰는 앱으로 동작한다.
class CloudConfig {
  static const supabaseUrl = String.fromEnvironment('MB_SUPABASE_URL');
  /// Supabase 의 publishable 키(sb_publishable_…, 예전 프로젝트는 anon 키). 공개돼도 되는 키지만 저장소에는 넣지 않는다.
  static const supabaseKey = String.fromEnvironment('MB_SUPABASE_KEY');
  static const powerSyncUrl = String.fromEnvironment('MB_POWERSYNC_URL');

  static bool get enabled => supabaseUrl.isNotEmpty && supabaseKey.isNotEmpty && powerSyncUrl.isNotEmpty;

  /// 개발용 앱인가(cloud.dev.json 의 MB_ENV=dev). 개발용은 개발 서버에 붙고, 앱 id·이름·기기 안 DB 가
  /// 운영 앱과 달라 한 기기에 나란히 깔린다(tool/env.sh, docs/SERVER_SETUP.md).
  static const isDev = String.fromEnvironment('MB_ENV') == 'dev';

  /// 로그인 메일 링크·Google·Apple 로그인이 앱으로 돌아오는 주소(앱 id 와 같다). Supabase 의 Redirect URLs 에도 넣는다.
  /// 개발용 앱 자동 로그인(공용 테스트 계정). cloud.dev.json 에만 넣는다(tool/dev_login_setup.sh).
  /// 운영 빌드에서는 값이 있어도 쓰지 않는다. 계정은 서버의 심사용 계정(review-login)과 같다.
  static const _devLoginEmail = String.fromEnvironment('MB_DEV_LOGIN_EMAIL');
  static const _devLoginCode = String.fromEnvironment('MB_DEV_LOGIN_CODE');
  static ({String email, String code})? get devLogin =>
      isDev && _devLoginEmail.isNotEmpty && _devLoginCode.length >= 12 ? (email: _devLoginEmail, code: _devLoginCode) : null;

  static const redirectUrl = isDev ? 'com.moneybookplus.app.dev://login-callback' : 'com.moneybookplus.app://login-callback';
}
