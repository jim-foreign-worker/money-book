/// 서버 주소·키는 저장소에 넣지 않고 빌드할 때 넣는다(docs/SERVER_SETUP.md).
///
///     flutter run --dart-define-from-file=cloud.json
///
/// 셋 중 하나라도 비면 로그인·동기화 없이 기기 안에서만 쓰는 앱으로 동작한다.
class CloudConfig {
  static const supabaseUrl = String.fromEnvironment('MB_SUPABASE_URL');
  /// Supabase 의 publishable 키(sb_publishable_…, 예전 프로젝트는 anon 키). 공개돼도 되는 키지만 저장소에는 넣지 않는다.
  static const supabaseKey = String.fromEnvironment('MB_SUPABASE_KEY');
  static const powerSyncUrl = String.fromEnvironment('MB_POWERSYNC_URL');

  static bool get enabled => supabaseUrl.isNotEmpty && supabaseKey.isNotEmpty && powerSyncUrl.isNotEmpty;

  /// 로그인 메일 링크·Google·Apple 로그인이 앱으로 돌아오는 주소. Supabase 의 Redirect URLs 에도 넣는다.
  static const redirectUrl = 'com.moneybookplus.app://login-callback';
}
