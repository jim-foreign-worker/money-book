import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:powersync/powersync.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/providers.dart';
import '../data/repository.dart';
import '../l10n/tr.dart';
import '../services/analytics.dart';
import '../services/cloud.dart';
import '../services/photo_sync.dart';
import '../services/shortfall_notifications.dart';
import 'app_settings.dart';

/// 앱이 지금 보여 줄 단계.
enum SessionPhase {
  /// 로그인 화면(서버가 설정되어 있고, 로그인도 '로그인 없이 쓰기'도 아직 고르지 않았을 때)
  login,

  /// 계정의 가계부를 받아오는 중
  syncing,

  /// 로그인 전 기록이 있고 계정에도 가계부가 있다: 이 기기 기록을 어떻게 할지 묻는다
  chooseMerge,

  /// 가계부를 쓴다
  ready,
}

class SessionState {
  const SessionState(this.phase, {this.repo, this.user, this.message});
  final SessionPhase phase;
  final LedgerRepository? repo;
  final CloudUser? user;

  /// 로그인 화면에 보여 줄 오류(번역 키)
  final String? message;

  SessionState copyWith({SessionPhase? phase, LedgerRepository? repo, CloudUser? user}) =>
      SessionState(phase ?? this.phase, repo: repo ?? this.repo, user: user ?? this.user);
}

/// 세션이 쓰는 것들. main() 이 넣는다(위젯 테스트에서는 없음 → 서버 없는 앱).
class SessionDeps {
  SessionDeps({required this.db, required this.cloud, required this.prefs, PhotoSync? photos})
      : photos = photos ?? (cloud == null ? null : PhotoSync(db, cloud));
  final PowerSyncDatabase db;
  final CloudService? cloud;
  final SharedPreferences prefs;

  /// 첨부 사진 파일 올리기·받기(서버가 있을 때만)
  final PhotoSync? photos;

  /// 계정의 가계부와 사진을 서버와 맞추기 시작한다.
  void connect() {
    unawaited(db.connect(connector: cloud!.connector()));
    photos?.start();
  }
}

final sessionDepsProvider = Provider<SessionDeps?>((ref) => null);
final initialSessionProvider = Provider<SessionState>((ref) => const SessionState(SessionPhase.ready));
final cloudProvider = Provider<CloudService?>((ref) => ref.watch(sessionDepsProvider)?.cloud);
final sessionProvider = NotifierProvider<SessionController, SessionState>(SessionController.new);

/// 메일 언어를 서버에 맞춰 둔다: 앱 언어가 바뀌거나 로그인하면 다시 보낸다(MoneyBookApp 이 지켜본다).
final emailLanguageSyncProvider = Provider<void>((ref) {
  final cloud = ref.watch(cloudProvider);
  if (cloud == null) return;
  final lang = emailLanguageOf(ref.watch(languageProvider), ref.watch(deviceLocaleProvider));
  ref.watch(sessionProvider.select((s) => s.user?.id));
  unawaited(cloud.setEmailLanguage(lang));
});

/// 지금 가계부에서 내 역할. 로그인 전이면 null.
final myRoleProvider = StreamProvider<String?>((ref) => ref.watch(repositoryProvider).watchMyRole());

/// 이 계정이 광고 없음인가. 로그인하지 않았으면 false. 서버에 못 물으면 지난번 답(없으면 false).
/// 앱이 다시 앞으로 오면 HomeShell 이 다시 묻는다(관리자가 바꾼 것이 반영되게).
final noAdsProvider = FutureProvider<bool>((ref) async {
  final cloud = ref.watch(cloudProvider);
  final userId = ref.watch(sessionProvider.select((s) => s.user?.id));
  if (cloud == null || userId == null) return false;
  final prefs = await SharedPreferences.getInstance();
  final key = 'noAds:$userId';
  try {
    final noAds = await cloud.myNoAds();
    await prefs.setBool(key, noAds);
    return noAds;
  } catch (_) {
    return prefs.getBool(key) ?? false;
  }
});
final householdsProvider = StreamProvider((ref) => ref.watch(repositoryProvider).watchHouseholds());

const _householdKey = 'householdId';
const _skipLoginKey = 'skipLogin';
const _pendingInviteKey = 'pendingInvite';

/// 로그인·로그아웃·가계부 고르기. 가계부가 바뀌면 [SessionState.repo] 가 바뀌고, 모든 화면이 새 가계부를 읽는다.
class SessionController extends Notifier<SessionState> {
  @override
  SessionState build() {
    final initial = ref.watch(initialSessionProvider);
    if (initial.phase == SessionPhase.syncing && initial.user != null) {
      Future.microtask(() => _syncThenOpen(initial.user!));
    }
    return initial;
  }

  SessionDeps get _d => ref.read(sessionDepsProvider)!;

  /// 앱 시작 때 첫 화면을 정한다.
  static Future<SessionState> start(SessionDeps d) async {
    final user = d.cloud?.currentUser;
    if (user != null) {
      d.connect();
      final repo = await _pick(d, user.id);
      return repo == null ? SessionState(SessionPhase.syncing, user: user) : SessionState(SessionPhase.ready, repo: repo, user: user);
    }
    if (d.cloud != null && d.prefs.getBool(_skipLoginKey) != true) return const SessionState(SessionPhase.login);
    return SessionState(SessionPhase.ready, repo: await _openLocal(d));
  }

  /// 로그인 없이 기기 안 가계부를 연다(없으면 기본값으로 만든다).
  static Future<LedgerRepository> _openLocal(SessionDeps d) async {
    await LedgerRepository.ensureDefaults(d.db, baseCurrency: localeCurrency(), name: defaultNamer());
    return (await _pick(d, localUserId))!;
  }

  /// 마지막으로 쓴 가계부 → 내가 주인인 가계부 → 가장 먼저 만든 가계부.
  static Future<LedgerRepository?> _pick(SessionDeps d, String userId) async {
    final saved = d.prefs.getString(_householdKey);
    final row = await d.db.getOptional(
        'SELECT id FROM households ORDER BY (id = ?) DESC, (owner_id = ?) DESC, created_at LIMIT 1', [saved ?? '', userId]);
    if (row == null) return null;
    return LedgerRepository(d.db, row['id'] as String, userId: userId);
  }

  /// 기본 이름(계좌·분류)은 기기 언어로.
  static String Function(String) defaultNamer() {
    final language = ui.PlatformDispatcher.instance.locale.languageCode;
    final nameLanguage = Tr.languages.contains(language) ? language : 'en';
    return (ko) => Tr.translate(nameLanguage, ko);
  }

  // ───────── 로그인 화면에서 ─────────

  Future<void> skipLogin() async {
    await _d.prefs.setBool(_skipLoginKey, true);
    state = SessionState(SessionPhase.ready, repo: await _openLocal(_d));
  }

  /// 만 14세 미만: 부모의 자녀 초대 코드를 받아 두었다가 로그인하자마자 수락한다.
  Future<void> setPendingInvite(String? code) async {
    if (code == null) {
      await _d.prefs.remove(_pendingInviteKey);
    } else {
      await _d.prefs.setString(_pendingInviteKey, code);
    }
  }

  /// 로그인 상태가 바뀌었다(로그인 화면, 메일 링크, 다른 곳에서 로그아웃).
  Future<void> authChanged(CloudUser? user) async {
    if (user != null && state.user?.id != user.id) {
      await _signedIn(user);
    } else if (user == null && state.user != null) {
      await _resetToSignedOut();
    }
  }

  Future<void> _signedIn(CloudUser user) async {
    final d = _d;
    state = SessionState(SessionPhase.syncing, user: user);
    try {
      final pending = d.prefs.getString(_pendingInviteKey);
      if (pending != null) {
        final household = await d.cloud!.acceptInvite(pending);
        await d.prefs.remove(_pendingInviteKey);
        await d.prefs.setString(_householdKey, household);
      }
      final server = await d.cloud!.myHouseholdIds();
      // 첫 실행 퍼널: 로그인 성공. 계정에 가계부가 없으면 새 가입으로 본다. 방법은 로그인 화면에서 고른 것(메일 링크면 email).
      // 자녀 계정인지는 HomeShell 이 역할을 본 뒤에 안다: 그때까지 보내지 않는다(자녀면 버린다).
      Analytics.instance.hold();
      Analytics.instance.track('login_done', {
        'method': Analytics.instance.loginMethod ?? 'email',
        'new_user': server.isEmpty && pending == null ? 'yes' : 'no',
      });
      Analytics.instance.loginMethod = null; // 다음 로그인(메일 링크 등)에 지난 방법이 붙지 않게
      final localOwners = await d.db.getAll('SELECT DISTINCT owner_id FROM households');
      final localIsMine = localOwners.every((r) => r['owner_id'] == localUserId || r['owner_id'] == user.id);
      if (!localIsMine) {
        await _clearAndSync(user); // 다른 계정이 남긴 기록(정상이라면 로그아웃 때 지워진다)
      } else if (server.isEmpty) {
        await _uploadLocal(user);
      } else if (!await LedgerRepository.hasUserData(d.db)) {
        await _clearAndSync(user);
      } else {
        state = SessionState(SessionPhase.chooseMerge, user: user);
      }
    } catch (e) {
      debugPrint('sign-in handoff failed ${e.runtimeType}');
      // 계정 확인을 못 했다(인터넷·잘못된 초대 코드 등): 이 기기 기록은 그대로 두고 로그아웃해서 다시 시도하게 한다.
      await d.cloud?.signOut().catchError((_) {});
      state = SessionState(SessionPhase.login, message: e is CloudException ? e.message : '계정을 확인하지 못했습니다. 다시 로그인해 주세요');
    }
  }

  /// 이 기기 기록을 계정에 올린다(계정에 가계부가 있으면 가계부가 하나 더 생긴다).
  Future<void> keepLocalRecords() => _uploadLocal(state.user!);

  /// 이 기기 기록을 지우고 계정의 가계부를 받는다.
  Future<void> discardLocalRecords() => _clearAndSync(state.user!);

  Future<void> _uploadLocal(CloudUser user) async {
    final d = _d;
    await LedgerRepository.claimLocalRows(d.db, user.id);
    await LedgerRepository.ensureDefaults(d.db, baseCurrency: localeCurrency(), name: defaultNamer(), owner: user.id);
    final repo = (await _pick(d, user.id))!;
    await d.prefs.setString(_householdKey, repo.householdId);
    d.connect();
    state = SessionState(SessionPhase.ready, repo: repo, user: user);
  }

  Future<void> _clearAndSync(CloudUser user) async {
    final d = _d;
    await d.photos?.stop();
    await d.db.disconnectAndClear();
    await _deletePhotos();
    d.connect();
    await _syncThenOpen(user);
  }

  Future<void> _syncThenOpen(CloudUser user) async {
    final d = _d;
    state = SessionState(SessionPhase.syncing, user: user);
    await d.db.waitForFirstSync();
    if (state.user?.id != user.id) return; // 기다리는 동안 로그아웃
    var repo = await _pick(d, user.id);
    if (repo == null) {
      // 계정에 가계부가 없다(처음 가입): 새로 만든다.
      await LedgerRepository.ensureDefaults(d.db, baseCurrency: localeCurrency(), name: defaultNamer(), owner: user.id);
      repo = (await _pick(d, user.id))!;
    }
    state = SessionState(SessionPhase.ready, repo: repo, user: user);
  }

  // ───────── 가계부 ─────────

  Future<void> switchHousehold(String householdId) async {
    await _d.prefs.setString(_householdKey, householdId);
    state = state.copyWith(repo: LedgerRepository(_d.db, householdId, userId: state.user?.id ?? localUserId));
  }

  /// 초대 코드로 들어간 가계부가 내려오면 그 가계부로 바꾼다.
  Future<bool> openJoinedHousehold(String householdId) async {
    final db = _d.db;
    final found = await db
        .watch('SELECT id FROM households WHERE id = ?', parameters: [householdId])
        .firstWhere((rs) => rs.isNotEmpty)
        .timeout(const Duration(seconds: 30), onTimeout: () => db.getAll('SELECT 1 WHERE 0'));
    if (found.isEmpty) return false;
    await switchHousehold(householdId);
    return true;
  }

  /// 가계부에서 나갔다: 그 가계부가 이 기기에서 사라지면 다른 가계부(없으면 새 가계부)를 연다.
  Future<void> leftHousehold(String householdId) async {
    final d = _d;
    final user = state.user!;
    await d.db
        .watch('SELECT id FROM households WHERE id = ?', parameters: [householdId])
        .firstWhere((rs) => rs.isEmpty)
        .timeout(const Duration(seconds: 30), onTimeout: () => d.db.getAll('SELECT 1 WHERE 0'));
    await d.prefs.remove(_householdKey);
    var repo = await _pick(d, user.id);
    if (repo == null || repo.householdId == householdId) {
      await LedgerRepository.ensureDefaults(d.db, baseCurrency: localeCurrency(), name: defaultNamer(), owner: user.id);
      repo = (await _pick(d, user.id))!;
    }
    state = state.copyWith(repo: repo);
  }

  // ───────── 로그아웃·탈퇴 ─────────

  /// 아직 서버에 올라가지 않은 변경 수.
  Future<int> pendingUploads() async => (await _d.db.get('SELECT COUNT(*) AS n FROM ps_crud'))['n'] as int;

  Future<void> signOut() async {
    await _d.cloud!.signOut();
    await _resetToSignedOut();
  }

  Future<void> deleteAccount() async {
    await _d.cloud!.deleteAccount();
    await _resetToSignedOut();
  }

  /// 이 기기의 계정 기록을 지우고 로그인 화면으로.
  Future<void> _resetToSignedOut() async {
    final d = _d;
    state = const SessionState(SessionPhase.syncing);
    await d.photos?.stop();
    await d.db.disconnectAndClear();
    await _deletePhotos();
    await d.prefs.remove(_householdKey);
    await d.prefs.remove(_skipLoginKey);
    await ShortfallNotifications.instance.clear();
    state = const SessionState(SessionPhase.login);
  }

  static Future<void> _deletePhotos() async {
    try {
      final dir = Directory(p.join((await getApplicationSupportDirectory()).path, 'attachments'));
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }
}
