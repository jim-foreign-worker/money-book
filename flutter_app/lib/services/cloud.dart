import 'dart:async';
import 'dart:io' show Platform, SocketException;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show PlatformDispatcher, debugPrint, kIsWeb;
import 'package:powersync/powersync.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart' as launcher show closeInAppWebView;

import '../data/repository.dart' show localUserId;
import 'cloud_config.dart';
import 'sync_upload.dart';

/// 로그인한 사용자.
class CloudUser {
  const CloudUser({required this.id, this.email = ''});
  final String id;
  final String email;
}

enum SignInProvider { google, apple }

/// 가계부 구성원. role: owner · admin · member · child
class FamilyMember {
  const FamilyMember({required this.userId, required this.role, required this.name});
  final String userId;
  final String role;
  final String name;
}

/// 초대 코드 미리 보기(로그인 전에도). 가계부 이름 등은 알려 주지 않는다.
class InviteInfo {
  const InviteInfo({required this.valid, required this.child});
  final bool valid;
  final bool child;
}

/// 머니북 Plus 상태(서버 my_plus). until: 끝나는 시각(평생이면 null, lifetime=true).
/// store: 지금 Plus 가 스토어 구독에서 왔으면 app_store · play_store 등(쿠폰·관리자 지급이면 null).
class PlusStatus {
  const PlusStatus({this.premium = false, this.until, this.lifetime = false, this.store, this.noAds = false});
  final bool premium;
  final DateTime? until;
  final bool lifetime;
  final String? store;
  final bool noAds;

  static const none = PlusStatus();

  factory PlusStatus.fromJson(Object? json) {
    if (json is! Map) return none;
    final raw = json['premium_until'];
    final lifetime = raw is String && raw == 'infinity';
    return PlusStatus(
      premium: json['premium'] == true,
      until: lifetime || raw is! String ? null : DateTime.tryParse(raw)?.toLocal(),
      lifetime: lifetime,
      store: json['premium_store'] is String ? json['premium_store'] as String : null,
      noAds: json['no_ads'] == true,
    );
  }
}

/// 화면에 보여 줄 오류. message 는 번역 키(한국어 원문).
class CloudException implements Exception {
  const CloudException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// 서버(로그인·가족·동기화) 기능. 테스트는 가짜로 바꾼다.
abstract class CloudService {
  /// 서버가 거부했다(권한·규칙). 다시 보내도 같다.
  static const rejected = '서버에서 처리하지 못했습니다';

  CloudUser? get currentUser;
  Stream<CloudUser?> get userChanges;

  /// Google·Apple 로그인은 앱으로 돌아오는 주소(딥 링크)가 있는 기기에서만.
  bool get supportsProviderSignIn;
  bool get supportsApple;

  /// 로그인 코드를 보낸다. [allowSignUp] 이 false 이고 이 이메일로 가입한 계정이 없으면
  /// 아무것도 보내지 않고 false 를 돌려준다(그때 화면이 약관 동의를 받고 다시 부른다).
  Future<bool> sendEmailCode(String email, {required bool allowSignUp});

  /// 서버가 보내는 메일(로그인 코드 등)의 언어(ko/en/vi). 처음 가입할 때 함께 보내고, 로그인돼 있으면
  /// 서버의 사용자 정보에도 적어 둔다(메일 문구가 이 값으로 한 언어만 고른다). 실패해도 조용히 넘어간다.
  Future<void> setEmailLanguage(String lang);
  Future<void> verifyEmailCode(String email, String code);
  Future<void> signInWith(SignInProvider provider);
  Future<void> signOut();
  Future<void> deleteAccount();

  Future<List<String>> myHouseholdIds();
  Future<InviteInfo> inviteInfo(String code);
  Future<String> createInvite(String householdId, {required bool child});
  Future<String> acceptInvite(String code);
  Future<List<FamilyMember>> members(String householdId);
  Future<void> removeMember(String householdId, String userId);

  /// 자녀를 어른 구성원으로 바꾼다(주인만). 그 뒤로 부모는 그 사람의 개인 계좌를 보지 못한다. 되돌릴 수 없다.
  Future<void> promoteChild(String householdId, String userId);

  /// 가계부 주인을 어른 구성원에게 넘긴다(주인만). 넘긴 사람은 관리자로 남는다.
  Future<void> transferOwnership(String householdId, String userId);
  Future<String> displayName();
  Future<void> setDisplayName(String name);

  /// 이 계정이 광고 없음인가(관리자가 켰거나, 나중에 '광고 제거'를 샀거나).
  Future<bool> myNoAds();

  /// 내 머니북 Plus·광고 제거 상태.
  Future<PlusStatus> myPlus();

  /// 사용 통계 이벤트를 보낸다(로그인하지 않아도 된다). 돌려주는 값: 서버가 저장한 개수.
  Future<int> trackEvents(List<Map<String, Object?>> events);

  PowerSyncBackendConnector connector();

  /// 첨부 사진 파일(저장소 attachments 버킷). 이미 있으면 올린 것으로 친다.
  Future<void> uploadPhoto(String path, Uint8List bytes);

  /// 없으면(아직 안 올라왔으면) null.
  Future<Uint8List?> downloadPhoto(String path);
}

bool get _hasDeepLinks => !kIsWeb && (Platform.isIOS || Platform.isAndroid || Platform.isMacOS);

/// 로그인 토큰을 PowerSync 에 넘기기 전에 새로 받아야 하나: 이미 만료됐거나 1분 안에 만료된다.
/// 만료 시각을 모르면 그대로 쓴다.
bool tokenNeedsRefresh(DateTime? expiresAt, DateTime now) =>
    expiresAt != null && expiresAt.isBefore(now.add(const Duration(minutes: 1)));

class SupabaseCloud implements CloudService {
  SupabaseCloud._(this._c);

  static Future<SupabaseCloud> init() async {
    await Supabase.initialize(
      url: CloudConfig.supabaseUrl,
      publishableKey: CloudConfig.supabaseKey,
      authOptions: const FlutterAuthClientOptions(authFlowType: AuthFlowType.pkce),
    );
    return SupabaseCloud._(Supabase.instance.client);
  }

  final SupabaseClient _c;

  static CloudUser? _user(User? u) => u == null ? null : CloudUser(id: u.id, email: u.email ?? '');

  String get _uid => _c.auth.currentUser?.id ?? (throw const CloudException('로그인이 필요합니다'));

  @override
  CloudUser? get currentUser => _user(_c.auth.currentUser);

  @override
  Stream<CloudUser?> get userChanges => _c.auth.onAuthStateChange.map((s) => _user(s.session?.user));

  @override
  bool get supportsProviderSignIn => _hasDeepLinks;

  @override
  // 어느 기기에서나 웹 방식이라 Android 에서도 된다. iPhone 에서 Apple 로 가입한 사람이 같은 가계부를 열 수 있다.
  bool get supportsApple => !kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS);

  /// 서버 오류를 화면에 보여 줄 문장으로.
  static Future<T> _guard<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on SocketException {
      throw const CloudException('인터넷 연결을 확인해 주세요');
    } on AuthException catch (e) {
      debugPrint('auth error ${e.statusCode} ${e.code}');
      if (e.code == 'otp_expired' || e.statusCode == '403') throw const CloudException('코드가 맞지 않거나 시간이 지났습니다');
      if (e.statusCode == '429') throw const CloudException('잠시 뒤에 다시 시도해 주세요');
      throw const CloudException('로그인하지 못했습니다');
    } on PostgrestException catch (e) {
      debugPrint('server error ${e.code}');
      final message = e.message;
      // 지금은 가족 초대가 무료라 서버가 이 오류를 내지 않는다. 나중에 Plus 전용으로 되돌릴 때를 위해 남겨 둔다.
      if (message.contains('requires premium')) throw const CloudException('가족 초대는 가계부 주인이 머니북 Plus를 쓸 때 열립니다');
      if (message.contains('invalid or expired')) throw const CloudException('초대 코드가 맞지 않거나 기간이 지났습니다');
      throw const CloudException('서버에서 처리하지 못했습니다');
    } on CloudException {
      rethrow;
    } catch (e) {
      debugPrint('cloud error ${e.runtimeType}');
      throw const CloudException('인터넷 연결을 확인해 주세요');
    }
  }

  @override
  Future<bool> sendEmailCode(String email, {required bool allowSignUp}) => _guard(() async {
        try {
          await _c.auth.signInWithOtp(
            email: email.trim(),
            shouldCreateUser: allowSignUp,
            data: {'lang': _emailLanguage},
            emailRedirectTo: _hasDeepLinks ? CloudConfig.redirectUrl : null,
          );
          return true;
        } on AuthException catch (e) {
          // 가입하지 않은 이메일: 서버가 'Signups not allowed for otp'(otp_disabled)로 거절한다.
          if (!allowSignUp && (e.code == 'otp_disabled' || e.message.contains('Signups not allowed'))) return false;
          rethrow;
        }
      });

  // 앱이 정해 주기 전(첫 화면 등)에도 기기 언어로 보낸다. 모르는 언어면 영어.
  String _emailLanguage = switch (PlatformDispatcher.instance.locale.languageCode) {
    final code when const {'ko', 'en', 'vi'}.contains(code) => code,
    _ => 'en',
  };

  @override
  Future<void> setEmailLanguage(String lang) async {
    _emailLanguage = lang;
    final user = _c.auth.currentUser;
    if (user == null || user.userMetadata?['lang'] == lang) return;
    try {
      await _c.auth.updateUser(UserAttributes(data: {'lang': lang}));
    } catch (e) {
      debugPrint('email language ${e.runtimeType}');
    }
  }

  @override
  Future<void> verifyEmailCode(String email, String code) => _guard(() async {
        try {
          await _c.auth.verifyOTP(email: email.trim(), token: code.trim(), type: OtpType.email);
        } on AuthException {
          // 메일 코드가 아니면 앱 심사용 고정 코드인지 서버에 묻는다(supabase/functions/review-login). 아니면 원래 오류.
          final tokenHash = await _reviewTokenHash(email, code);
          if (tokenHash == null) rethrow;
          await _c.auth.verifyOTP(tokenHash: tokenHash, type: OtpType.magiclink);
        }
      });

  /// 심사용 계정·고정 코드가 맞으면 로그인 토큰, 아니면(또는 물어보지 못하면) null.
  Future<String?> _reviewTokenHash(String email, String code) async {
    if (code.trim().length < 12) return null; // 서버가 받는 고정 코드는 12자 이상: 평소 6자리 코드로는 부르지 않는다.
    try {
      final res = await _c.functions.invoke('review-login', body: {'email': email.trim(), 'code': code.trim()});
      final data = res.data;
      return data is Map && data['token_hash'] is String ? data['token_hash'] as String : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> signInWith(SignInProvider provider) => _guard(() async {
        // iOS 는 앱 안 브라우저(SFSafariViewController)로 연다. 앱 주소로 돌아와 로그인이 끝나도 그 창은 저절로 닫히지 않아
        // 구글 화면이 '계속 로딩'으로 남는다(2026-12-14 확인). 로그인되면 닫는다.
        if (Platform.isIOS) _closeAuthViewOnSignIn();
        await _c.auth.signInWithOAuth(
          provider == SignInProvider.google ? OAuthProvider.google : OAuthProvider.apple,
          redirectTo: CloudConfig.redirectUrl,
          authScreenLaunchMode: Platform.isMacOS ? LaunchMode.externalApplication : LaunchMode.platformDefault,
        );
      });

  StreamSubscription<AuthState>? _authViewCloser;
  void _closeAuthViewOnSignIn() {
    _authViewCloser?.cancel();
    late final StreamSubscription<AuthState> sub;
    sub = _c.auth.onAuthStateChange.listen((s) {
      if (s.event != AuthChangeEvent.signedIn) return;
      sub.cancel();
      if (identical(_authViewCloser, sub)) _authViewCloser = null;
      launcher.closeInAppWebView();
    });
    _authViewCloser = sub;
    // 사용자가 창을 그냥 닫으면 로그인 이벤트가 오지 않는다: 10분 뒤에는 듣기를 그만둔다.
    // 그 사이 다시 시도해 새로 듣고 있다면 그것은 건드리지 않는다(자기 것만 끈다).
    Future<void>.delayed(const Duration(minutes: 10), () {
      sub.cancel();
      if (identical(_authViewCloser, sub)) _authViewCloser = null;
    });
  }

  @override
  Future<void> signOut() => _guard(() => _c.auth.signOut(scope: SignOutScope.local));

  @override
  Future<void> deleteAccount() => _guard(() async {
        await _c.rpc<void>('delete_my_account');
        // 서버의 사용자가 이미 지워졌으므로 이 기기의 로그인만 지운다.
        await _c.auth.signOut(scope: SignOutScope.local);
      });

  @override
  Future<List<String>> myHouseholdIds() => _guard(() async {
        final rows = await _c.from('household_members').select('household_id').eq('user_id', _uid);
        return [for (final r in rows) r['household_id'] as String];
      });

  @override
  Future<InviteInfo> inviteInfo(String code) => _guard(() async {
        final result = await _c.rpc<dynamic>('invite_info', params: {'invite_code': code.trim()});
        final row = result is List ? (result.isEmpty ? null : result.first) : result;
        return InviteInfo(valid: row?['valid'] == true, child: row?['role'] == 'child');
      });

  @override
  Future<String> createInvite(String householdId, {required bool child}) => _guard(() async {
        final row = await _c
            .from('household_invites')
            .insert({
              'household_id': householdId,
              'created_by': _uid,
              'role': child ? 'child' : 'member',
              'guardian_consent': child, // 자녀 초대는 화면에서 법정대리인 동의를 받은 뒤에만 만든다
            })
            .select('code')
            .single();
        return row['code'] as String;
      });

  @override
  Future<String> acceptInvite(String code) =>
      _guard(() async => await _c.rpc<dynamic>('accept_invite', params: {'invite_code': code.trim()}) as String);

  @override
  Future<List<FamilyMember>> members(String householdId) => _guard(() async {
        final rows = await _c
            .from('household_members')
            .select('user_id, role, joined_at')
            .eq('household_id', householdId)
            .order('joined_at');
        final ids = [for (final r in rows) r['user_id'] as String];
        final names = {
          for (final p in await _c.from('profiles').select('user_id, display_name').inFilter('user_id', ids))
            p['user_id'] as String: p['display_name'] as String? ?? '',
        };
        return [
          for (final r in rows)
            FamilyMember(userId: r['user_id'] as String, role: r['role'] as String, name: names[r['user_id']] ?? ''),
        ];
      });

  @override
  Future<void> removeMember(String householdId, String userId) => _guard(
      () => _c.from('household_members').delete().eq('household_id', householdId).eq('user_id', userId));

  @override
  Future<void> promoteChild(String householdId, String userId) => _guard(() async {
        // 권한이 없으면 서버는 오류 없이 0행을 바꾼다: 바뀐 행이 없으면 실패로 본다.
        final rows = await _c
            .from('household_members')
            .update({'role': 'member'})
            .eq('household_id', householdId)
            .eq('user_id', userId)
            .eq('role', 'child')
            .select('user_id');
        if (rows.isEmpty) throw const CloudException('서버에서 처리하지 못했습니다');
      });

  @override
  Future<void> transferOwnership(String householdId, String userId) =>
      _guard(() => _c.rpc<void>('transfer_household', params: {'h': householdId, 'new_owner': userId}));

  @override
  Future<bool> myNoAds() => _guard(() async => await _c.rpc<dynamic>('my_no_ads') == true);

  @override
  Future<PlusStatus> myPlus() => _guard(() async => PlusStatus.fromJson(await _c.rpc<dynamic>('my_plus')));

  @override
  Future<int> trackEvents(List<Map<String, Object?>> events) async {
    final n = await _c.rpc<dynamic>('track_events', params: {'events': events});
    return n is int ? n : 0;
  }

  @override
  Future<String> displayName() => _guard(() async {
        final row = await _c.from('profiles').select('display_name').eq('user_id', _uid).maybeSingle();
        return row?['display_name'] as String? ?? '';
      });

  @override
  Future<void> setDisplayName(String name) =>
      _guard(() => _c.from('profiles').update({'display_name': name.trim()}).eq('user_id', _uid));

  @override
  PowerSyncBackendConnector connector() => _SupabaseConnector(_c);

  StorageFileApi get _photos => _c.storage.from('attachments');

  @override
  Future<void> uploadPhoto(String path, Uint8List bytes) async {
    try {
      await _photos.uploadBinary(path, bytes, fileOptions: const FileOptions(contentType: 'image/jpeg'));
    } on StorageException catch (e) {
      if (e.statusCode == '409' || e.message.contains('already exists')) return; // 다른 기기나 지난번에 이미 올렸다
      throw CloudException(e.statusCode == '403' || e.statusCode == '400' ? CloudService.rejected : '인터넷 연결을 확인해 주세요');
    } on SocketException {
      throw const CloudException('인터넷 연결을 확인해 주세요');
    }
  }

  @override
  Future<Uint8List?> downloadPhoto(String path) async {
    try {
      return await _photos.download(path);
    } on StorageException catch (e) {
      // 저장소는 없는 파일에 400 "Object not found" 를 주기도 한다. 다른 400(인증 만료 등)은 오류로 둔다.
      if (e.statusCode == '404' || e.message.toLowerCase().contains('not found')) return null;
      throw const CloudException('인터넷 연결을 확인해 주세요');
    } on SocketException {
      throw const CloudException('인터넷 연결을 확인해 주세요');
    }
  }
}

/// PowerSync ↔ Supabase. 받기는 PowerSync 서비스가, 올리기는 이 클래스가 Supabase 에 직접 한다(RLS 를 거친다).
class _SupabaseConnector extends PowerSyncBackendConnector {
  _SupabaseConnector(this._c);

  final SupabaseClient _c;

  /// 진행 중인 토큰 갱신. 새 토큰을 달라고 하면 이것이 끝날 때까지 기다린다.
  Future<void>? _refreshing;

  // 로그인 토큰은 1시간짜리다. PowerSync 는 만료 직전·직후에 새 토큰을 달라고 하는데, 그때 Supabase 가 아직 갱신하지 않은
  // 옛 토큰을 그대로 주면 받기가 끊긴 채로 남았다(화면은 '연결됨', 실제로는 다른 기기의 변경을 못 받음). 그래서 곧 만료될
  // 토큰은 직접 갱신한 뒤에 넘긴다.
  @override
  Future<PowerSyncCredentials?> fetchCredentials() async {
    await _refreshing;
    var session = _c.auth.currentSession;
    if (session == null) return null;
    if (tokenNeedsRefresh(_expiry(session), DateTime.now())) {
      await _refresh();
      session = _c.auth.currentSession;
      if (session == null) return null;
    }
    return PowerSyncCredentials(
      endpoint: CloudConfig.powerSyncUrl,
      token: session.accessToken,
      userId: session.user.id,
      expiresAt: _expiry(session),
    );
  }

  @override
  void invalidateCredentials() => unawaited(_refresh());

  static DateTime? _expiry(Session s) => s.expiresAt == null ? null : DateTime.fromMillisecondsSinceEpoch(s.expiresAt! * 1000);

  /// 갱신은 한 번에 하나만. 실패하면(오프라인 등) 조용히 넘어가고, PowerSync 가 잠시 뒤 다시 부른다.
  Future<void> _refresh() => _refreshing ??= _c.auth
      .refreshSession()
      .timeout(const Duration(seconds: 10))
      .then<void>((_) {}, onError: (Object _) {})
      .whenComplete(() => _refreshing = null);

  @override
  Future<void> uploadData(PowerSyncDatabase database) async {
    // 여러 거래(트랜잭션)에 걸친 변경을 한 번에 가져와 묶어 올린다. 남은 변경이 있으면 PowerSync 가 다시 부른다.
    final batch = await database.getCrudBatch(limit: 500);
    if (batch == null) return;
    final userId = _c.auth.currentUser?.id;
    if (userId == null) return;
    final rejected = await uploadChanges(database, batch.crud, batch.complete, _SupabaseTarget(_c), userId: userId, localUserId: localUserId);
    // 거부된 변경은 rejected_uploads 에 남고, 설정 화면이 그 표를 보고 알린다.
    if (rejected > 0) debugPrint('upload rejected $rejected');
  }
}

class _SupabaseTarget implements UploadTarget {
  _SupabaseTarget(this._c);
  final SupabaseClient _c;

  Future<T> _run<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on PostgrestException catch (e) {
      if (isRejectedByServer(e.code)) throw UploadRejected(e.code!, e.message);
      rethrow; // 네트워크 등: PowerSync 가 잠시 뒤 다시 시도한다
    }
  }

  @override
  Future<bool> update(String table, String id, Map<String, Object?> data) => _run(() async {
        final rows = await _c.from(table).update(data).eq('id', id).select('id');
        return rows.isNotEmpty;
      });

  @override
  Future<void> insert(String table, Map<String, Object?> row) => _run(() => _c.from(table).insert(row));

  // 지울 권한이 없으면 서버는 오류 없이 0행을 지운다. 그 행이 아직 보이면 거부로 알린다
  // (그냥 넘어가면 다음 동기화 때 말없이 되살아난다). 이미 다른 기기가 지웠으면 보이지 않으니 그대로 끝.
  static const _notDeleted = UploadRejected('42501', 'row was not deleted (no permission)');

  @override
  Future<void> delete(String table, String id) => _run(() async {
        final deleted = await _c.from(table).delete().eq('id', id).select('id');
        if (deleted.isEmpty && (await _c.from(table).select('id').eq('id', id)).isNotEmpty) throw _notDeleted;
      });

  @override
  Future<Set<String>> existingIds(String table, List<String> ids) => _run(() async {
        final rows = await _c.from(table).select('id').inFilter('id', ids);
        return {for (final r in rows) r['id'] as String};
      });

  // defaultToNull: false — 일부 행에만 없는 칸은 한 행씩 넣을 때처럼 서버 기본값을 쓴다.
  @override
  Future<void> insertAll(String table, List<Map<String, Object?>> rows) =>
      _run(() => _c.from(table).insert(rows, defaultToNull: false));

  // 하나라도 남으면 거부로 알린다: 부르는 쪽이 한 행씩 다시 지워 남은 행만 거부로 기록한다.
  @override
  Future<void> deleteAll(String table, List<String> ids) => _run(() async {
        final deleted = {for (final r in await _c.from(table).delete().inFilter('id', ids).select('id')) r['id'] as String};
        final left = [for (final id in ids) if (!deleted.contains(id)) id];
        if (left.isNotEmpty && (await existingIds(table, left)).isNotEmpty) throw _notDeleted;
      });
}
