import 'dart:async';
import 'dart:typed_data';

import 'package:money_book/services/cloud.dart';
import 'package:powersync/powersync.dart';

/// 서버 없이 쓰는 가짜 CloudService. 호출을 calls 에 적는다.
class FakeCloud implements CloudService {
  FakeCloud({this.serverHouseholds = const [], this.invite = const InviteInfo(valid: true, child: true)});

  List<String> serverHouseholds;
  InviteInfo invite;
  final calls = <String>[];
  final _users = StreamController<CloudUser?>.broadcast();
  CloudUser? _user;
  CloudException? failNext;

  void _call(String name) {
    calls.add(name);
    final f = failNext;
    if (f != null) {
      failNext = null;
      throw f;
    }
  }

  void signInAs(CloudUser user) {
    _user = user;
    _users.add(user);
  }

  @override
  CloudUser? get currentUser => _user;
  @override
  Stream<CloudUser?> get userChanges => _users.stream;
  @override
  bool get supportsProviderSignIn => true;
  @override
  bool get supportsApple => true;
  String? emailLanguage;
  @override
  Future<void> setEmailLanguage(String lang) async => emailLanguage = lang;

  /// 가입한 이메일들. 여기 없는 이메일은 [allowSignUp] 없이는 코드를 보내지 않는다.
  Set<String> registered = {};
  @override
  Future<bool> sendEmailCode(String email, {required bool allowSignUp}) async {
    if (!allowSignUp && !registered.contains(email)) {
      _call('noAccount:$email');
      return false;
    }
    _call('sendEmailCode:$email${allowSignUp ? ':signUp' : ''}');
    return true;
  }
  @override
  Future<void> verifyEmailCode(String email, String code) async => _call('verify:$email:$code');
  @override
  Future<void> signInWith(SignInProvider provider) async => _call('provider:${provider.name}');
  @override
  Future<void> signOut() async {
    _call('signOut');
    _user = null;
  }

  @override
  Future<void> deleteAccount() async {
    _call('deleteAccount');
    _user = null;
  }

  @override
  Future<List<String>> myHouseholdIds() async {
    _call('myHouseholdIds');
    return serverHouseholds;
  }

  @override
  Future<InviteInfo> inviteInfo(String code) async {
    _call('inviteInfo:$code');
    return invite;
  }

  @override
  Future<String> createInvite(String householdId, {required bool child}) async {
    _call('createInvite:${child ? 'child' : 'member'}');
    return 'CODE123';
  }

  @override
  Future<String> acceptInvite(String code) async {
    _call('acceptInvite:$code');
    return 'joined-household';
  }

  @override
  Future<List<FamilyMember>> members(String householdId) async =>
      [FamilyMember(userId: _user?.id ?? 'u1', role: 'owner', name: '나'), ...others];

  /// 나 말고 다른 구성원(테스트가 넣는다).
  List<FamilyMember> others = [];
  @override
  Future<void> removeMember(String householdId, String userId) async => _call('remove:$userId');
  @override
  Future<void> transferOwnership(String householdId, String userId) async {
    _call('transfer:$userId');
    others = [for (final m in others) m.userId == userId ? FamilyMember(userId: m.userId, role: 'owner', name: m.name) : m];
  }
  @override
  Future<void> promoteChild(String householdId, String userId) async {
    _call('promote:$userId');
    others = [for (final m in others) m.userId == userId ? FamilyMember(userId: m.userId, role: 'member', name: m.name) : m];
  }
  bool noAds = false;
  @override
  Future<bool> myNoAds() async => noAds;
  PlusStatus plus = PlusStatus.none;
  @override
  Future<PlusStatus> myPlus() async => plus;

  /// 보낸 사용 통계 이벤트.
  final events = <Map<String, Object?>>[];
  @override
  Future<int> trackEvents(List<Map<String, Object?>> list) async {
    events.addAll(list);
    return list.length;
  }
  @override
  Future<String> displayName() async => '나';
  @override
  Future<void> setDisplayName(String name) async => _call('setName:$name');

  @override
  PowerSyncBackendConnector connector() => _NoServer();

  /// 가짜 저장소: 경로 → 파일
  final storage = <String, Uint8List>{};

  @override
  Future<void> uploadPhoto(String path, Uint8List bytes) async {
    _call('upload:$path');
    storage[path] = bytes;
  }

  @override
  Future<Uint8List?> downloadPhoto(String path) async {
    _call('download:$path');
    return storage[path];
  }
}

/// 서버에 연결하지 않는 연결자(자격 증명이 없으면 PowerSync 는 연결을 시도하지 않는다).
class _NoServer extends PowerSyncBackendConnector {
  @override
  Future<PowerSyncCredentials?> fetchCredentials() async => null;
  @override
  Future<void> uploadData(PowerSyncDatabase database) async {}
}
