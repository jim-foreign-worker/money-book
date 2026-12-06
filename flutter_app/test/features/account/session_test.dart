import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/app/session.dart';
import 'package:money_book/data/providers.dart';
import 'package:money_book/data/repository.dart';
import 'package:money_book/services/cloud.dart';
import 'package:powersync/powersync.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_cloud.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late PowerSyncDatabase db;
  late SharedPreferences prefs;
  const me = CloudUser(id: '11111111-1111-1111-1111-111111111111', email: 'me@example.com');

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    dir = await Directory.systemTemp.createTemp('mb_session');
    db = await openDatabase(directory: dir.path);
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  Future<ProviderContainer> container(FakeCloud? cloud) async {
    final deps = SessionDeps(db: db, cloud: cloud, prefs: prefs);
    final initial = await SessionController.start(deps);
    final c = ProviderContainer(overrides: [
      sessionDepsProvider.overrideWithValue(deps),
      initialSessionProvider.overrideWithValue(initial),
      repositoryProvider.overrideWith((ref) => ref.watch(sessionProvider).repo!),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  Future<void> addExpense(LedgerRepository repo) async {
    final cash = (await db.get('SELECT id FROM accounts LIMIT 1'))['id'] as String;
    await db.execute(
        "INSERT INTO transactions (id, household_id, account_id, day_number, kind, amount, created_by) VALUES (?, ?, ?, 1, 'expense', '1', ?)",
        [newId(), repo.householdId, cash, repo.userId]);
  }

  test('서버가 없으면 로그인 없이 바로 가계부', () async {
    final c = await container(null);
    expect(c.read(sessionProvider).phase, SessionPhase.ready);
    expect(c.read(repositoryProvider).userId, localUserId);
  });

  test('서버가 있으면 처음엔 로그인 화면, 로그인 없이 쓰기를 고르면 다음부터 바로 가계부', () async {
    final c = await container(FakeCloud());
    expect(c.read(sessionProvider).phase, SessionPhase.login);
    await c.read(sessionProvider.notifier).skipLogin();
    expect(c.read(sessionProvider).phase, SessionPhase.ready);
    final again = await SessionController.start(SessionDeps(db: db, cloud: FakeCloud(), prefs: prefs));
    expect(again.phase, SessionPhase.ready);
  });

  test('계정에 가계부가 없으면 이 기기 기록을 내 것으로 바꿔 올린다', () async {
    final c = await container(FakeCloud());
    await c.read(sessionProvider.notifier).skipLogin();
    await addExpense(c.read(repositoryProvider));
    await c.read(sessionProvider.notifier).authChanged(me);
    final s = c.read(sessionProvider);
    expect(s.phase, SessionPhase.ready);
    expect(s.repo!.userId, me.id);
    expect((await db.get('SELECT owner_id FROM households'))['owner_id'], me.id);
    expect((await db.get('SELECT created_by FROM transactions'))['created_by'], me.id);
    expect(await db.getAll("SELECT id FROM accounts WHERE owner_id = 'local'"), isEmpty);
  });

  test('계정에도 가계부가 있고 이 기기에도 기록이 있으면 묻는다 → 올리기', () async {
    final c = await container(FakeCloud(serverHouseholds: ['server-household']));
    await c.read(sessionProvider.notifier).skipLogin();
    await addExpense(c.read(repositoryProvider));
    await c.read(sessionProvider.notifier).authChanged(me);
    expect(c.read(sessionProvider).phase, SessionPhase.chooseMerge);
    await c.read(sessionProvider.notifier).keepLocalRecords();
    expect(c.read(sessionProvider).phase, SessionPhase.ready);
    expect((await db.get('SELECT created_by FROM transactions'))['created_by'], me.id);
  });

  test('자녀 초대 코드를 받아 두었으면 로그인하자마자 수락한다', () async {
    final cloud = FakeCloud();
    final c = await container(cloud);
    await c.read(sessionProvider.notifier).setPendingInvite('KID1');
    await c.read(sessionProvider.notifier).skipLogin();
    await c.read(sessionProvider.notifier).authChanged(me);
    expect(cloud.calls.first, 'acceptInvite:KID1');
    expect(prefs.getString('pendingInvite'), isNull);
  });

  test('계정 확인에 실패하면 로그아웃하고 로그인 화면에 이유를 보여 준다(기기 기록은 그대로)', () async {
    final cloud = FakeCloud()..failNext = const CloudException('인터넷 연결을 확인해 주세요');
    final c = await container(cloud);
    await c.read(sessionProvider.notifier).skipLogin();
    await addExpense(c.read(repositoryProvider));
    await c.read(sessionProvider.notifier).authChanged(me);
    expect(c.read(sessionProvider).phase, SessionPhase.login);
    expect(c.read(sessionProvider).message, '인터넷 연결을 확인해 주세요');
    expect(cloud.calls, contains('signOut'));
    expect(await db.getAll('SELECT id FROM transactions'), hasLength(1));
  });

  test('로그아웃하면 이 기기의 계정 기록을 지우고 로그인 화면으로', () async {
    final c = await container(FakeCloud());
    await c.read(sessionProvider.notifier).skipLogin();
    await addExpense(c.read(repositoryProvider));
    await c.read(sessionProvider.notifier).authChanged(me);
    await c.read(sessionProvider.notifier).signOut();
    expect(c.read(sessionProvider).phase, SessionPhase.login);
    expect(await db.getAll('SELECT id FROM transactions'), isEmpty);
    expect(await db.getAll('SELECT id FROM households'), isEmpty);
  });

  test('탈퇴도 서버에 요청한 뒤 같은 정리를 한다', () async {
    final cloud = FakeCloud();
    final c = await container(cloud);
    await c.read(sessionProvider.notifier).skipLogin();
    await c.read(sessionProvider.notifier).authChanged(me);
    await c.read(sessionProvider.notifier).deleteAccount();
    expect(cloud.calls, contains('deleteAccount'));
    expect(c.read(sessionProvider).phase, SessionPhase.login);
  });
}
