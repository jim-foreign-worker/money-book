import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_book/app/session.dart';
import 'package:money_book/data/providers.dart';
import 'package:money_book/features/account/family_page.dart';
import 'package:money_book/features/account/login_page.dart';
import 'package:money_book/features/settings/settings_page.dart';
import 'package:money_book/services/cloud.dart';
import 'package:money_book/ui/google_logo.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../feature_test_helpers.dart';
import 'fake_cloud.dart';


Future<void> _pump(WidgetTester tester, FakeCloud cloud, Widget page, {CloudUser? user, String? role}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  // 화면은 DB 를 쓰지 않지만 세션에는 DB 가 있어야 한다: 임시 DB.
  final db = (await tester.runAsync(() async {
    final dir = await Directory.systemTemp.createTemp('mb_account');
    addTearDown(() => dir.delete(recursive: true).catchError((_) => dir));
    return openDatabase(directory: dir.path);
  }))!;
  addTearDown(() => tester.runAsync(() => db.close().timeout(const Duration(seconds: 2), onTimeout: () {})));
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      sessionDepsProvider.overrideWithValue(SessionDeps(db: db, cloud: cloud, prefs: prefs)),
      initialSessionProvider.overrideWithValue(SessionState(user == null ? SessionPhase.login : SessionPhase.ready, user: user)),
      repositoryProvider.overrideWithValue(FakeRepo()),
      householdsProvider.overrideWithValue(const AsyncValue.data([])),
      myRoleProvider.overrideWithValue(AsyncValue.data(role)),
    ],
    child: MaterialApp(locale: const Locale('ko'), home: page),
  ));
  await tester.pumpAndSettle();
}

void main() {
  for (final (platform, googleFirst) in [(TargetPlatform.android, true), (TargetPlatform.iOS, false)]) {
    testWidgets('Google·Apple 로그인이 모두 있고, 그 기기에서 많이 쓰는 것이 먼저다: $platform', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      await _pump(tester, FakeCloud(), const LoginPage(firstRun: true));
      final google = tester.getCenter(find.text('Google로 계속하기')).dy, apple = tester.getCenter(find.text('Apple로 계속하기')).dy;
      expect(google < apple, googleFirst);
      expect(find.byType(GoogleLogo), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('이미 가입한 계정은 동의 없이 이메일 코드로 로그인한다', (tester) async {
    final cloud = FakeCloud()..registered = {'me@example.com'};
    await _pump(tester, cloud, const LoginPage(firstRun: true));
    FilledButton send() => tester.widget(find.byKey(const ValueKey('login.sendCode')));
    expect(find.byKey(const ValueKey('login.agree')), findsNothing);
    expect(find.text('Apple로 계속하기'), findsOneWidget);
    expect(find.text('로그인 없이 이 기기에서만 쓰기'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('login.email')), 'not-an-email');
    await tester.tap(find.byKey(const ValueKey('login.sendCode')));
    await tester.pumpAndSettle();
    expect(find.text('이메일 주소를 확인해 주세요'), findsOneWidget);
    expect(cloud.calls, isEmpty);

    await tester.enterText(find.byKey(const ValueKey('login.email')), 'me@example.com');
    expect(send().onPressed, isNotNull);
    await tester.tap(find.byKey(const ValueKey('login.sendCode')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('login.agree')), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('login.code')), '123456');
    await tester.tap(find.byKey(const ValueKey('login.verify')));
    await tester.pumpAndSettle();
    expect(cloud.calls, ['sendEmailCode:me@example.com', 'verify:me@example.com:123456']);
  });

  testWidgets('코드 다시 보내기는 60초 뒤에 열리고, 누르면 바로 보낸다', (tester) async {
    final cloud = FakeCloud()..registered = {'me@example.com', 'other@example.com'};
    await _pump(tester, cloud, const LoginPage(firstRun: true));
    TextButton resend() => tester.widget(find.byKey(const ValueKey('login.resend')));
    FilledButton send() => tester.widget(find.byKey(const ValueKey('login.sendCode')));
    await tester.enterText(find.byKey(const ValueKey('login.email')), 'me@example.com');
    await tester.tap(find.byKey(const ValueKey('login.sendCode')));
    await tester.pump();
    await tester.pump();
    expect(resend().onPressed, isNull);
    expect(find.text('코드 다시 보내기 (60초)'), findsOneWidget);
    await tester.pump(const Duration(seconds: 20));
    expect(find.text('코드 다시 보내기 (40초)'), findsOneWidget);

    // 이메일 칸으로 돌아가도 같은 주소는 기다려야 하고, 다른 주소는 바로 보낼 수 있다.
    await tester.tap(find.byKey(const ValueKey('login.otherEmail')));
    await tester.pump();
    expect(send().onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('login.email')), 'other@example.com');
    await tester.pump();
    expect(send().onPressed, isNotNull);
    await tester.tap(find.byKey(const ValueKey('login.sendCode')));
    await tester.pumpAndSettle();
    expect(cloud.calls.last, 'sendEmailCode:other@example.com');

    await tester.enterText(find.byKey(const ValueKey('login.code')), '111111');
    await tester.pump(const Duration(seconds: 61));
    expect(find.text('코드 다시 보내기'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('login.resend')));
    await tester.pump();
    await tester.pump();
    expect(cloud.calls.where((c) => c == 'sendEmailCode:other@example.com'), hasLength(2));
    expect(find.text('새 코드를 보냈습니다. 가장 최근에 받은 메일의 코드를 넣어 주세요.'), findsOneWidget);
    expect(find.text('111111'), findsNothing);
    expect(resend().onPressed, isNull);
  });

  testWidgets('가입한 계정이 없는 이메일은 동의해야 가입 코드를 보낸다', (tester) async {
    final cloud = FakeCloud();
    await _pump(tester, cloud, const LoginPage(firstRun: true));
    FilledButton send() => tester.widget(find.byKey(const ValueKey('login.sendCode')));
    await tester.enterText(find.byKey(const ValueKey('login.email')), 'new@example.com');
    await tester.tap(find.byKey(const ValueKey('login.sendCode')));
    await tester.pumpAndSettle();
    expect(cloud.calls, ['noAccount:new@example.com']);
    expect(find.byKey(const ValueKey('login.agree')), findsOneWidget);
    expect(find.text('동의하고 가입 코드 받기'), findsOneWidget);
    expect(send().onPressed, isNull);

    await tester.tap(find.byKey(const ValueKey('login.agree')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('login.sendCode')));
    await tester.pumpAndSettle();
    expect(cloud.calls.last, 'sendEmailCode:new@example.com:signUp');
    expect(find.byKey(const ValueKey('login.code')), findsOneWidget);
  });

  testWidgets('새 가입 안내가 뜬 뒤 이메일을 바꾸면 다시 로그인 전용으로 알아본다', (tester) async {
    final cloud = FakeCloud()..registered = {'me@example.com'};
    await _pump(tester, cloud, const LoginPage(firstRun: true));
    await tester.enterText(find.byKey(const ValueKey('login.email')), 'typo@example.com');
    await tester.tap(find.byKey(const ValueKey('login.sendCode')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('login.agree')), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('login.email')), 'me@example.com');
    await tester.pump();
    expect(find.byKey(const ValueKey('login.agree')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('login.sendCode')));
    await tester.pumpAndSettle();
    expect(cloud.calls.last, 'sendEmailCode:me@example.com');
  });

  testWidgets('만 14세 미만은 자녀 초대 코드를 확인해야 로그인할 수 있다', (tester) async {
    final cloud = FakeCloud(invite: const InviteInfo(valid: true, child: false));
    await _pump(tester, cloud, const LoginPage(firstRun: true));
    await tester.tap(find.byKey(const ValueKey('login.childMode')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('login.agree')));
    await tester.pump();
    FilledButton send() => tester.widget(find.byKey(const ValueKey('login.sendCode')));
    expect(send().onPressed, isNull);

    await tester.enterText(find.byKey(const ValueKey('login.invite')), 'ADULT');
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(find.text('자녀 초대 코드가 아닙니다. 부모님께 자녀 초대 코드를 받아 주세요'), findsOneWidget);
    expect(send().onPressed, isNull);

    cloud.invite = const InviteInfo(valid: true, child: true);
    await tester.enterText(find.byKey(const ValueKey('login.invite')), 'KID1');
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(send().onPressed, isNotNull);
    await tester.enterText(find.byKey(const ValueKey('login.email')), 'kid@example.com');
    await tester.tap(find.byKey(const ValueKey('login.sendCode')));
    await tester.pumpAndSettle();
    expect(cloud.calls.last, 'sendEmailCode:kid@example.com:signUp');
  });

  testWidgets('자녀 초대는 법정대리인 동의를 받아야 코드를 만든다', (tester) async {
    final cloud = FakeCloud();
    await _pump(tester, cloud, const FamilyPage(), user: const CloudUser(id: 'u1'), role: 'owner');
    await tester.tap(find.byKey(const ValueKey('family.inviteChild')));
    await tester.pumpAndSettle();
    TextButton make() => tester.widget(find.widgetWithText(TextButton, '초대 코드 만들기'));
    expect(make().onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('family.consent')));
    await tester.pump();
    await tester.tap(find.text('초대 코드 만들기'));
    await tester.pumpAndSettle();
    expect(cloud.calls, ['createInvite:child']);
    expect(find.text('CODE123'), findsOneWidget);
  });

  testWidgets('주인은 자녀를 어른 구성원으로 바꿀 수 있다(확인 후)', (tester) async {
    final cloud = FakeCloud()..others = [const FamilyMember(userId: 'kid', role: 'child', name: '민지')];
    await _pump(tester, cloud, const FamilyPage(), user: const CloudUser(id: 'u1'), role: 'owner');
    final promote = find.byKey(const ValueKey('family.promote.kid'));
    expect(promote, findsOneWidget);

    // 취소하면 아무것도 하지 않는다.
    await tester.tap(promote);
    await tester.pumpAndSettle();
    expect(find.text('민지 님을 어른 구성원으로 바꿀까요?'), findsOneWidget);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(cloud.calls, isEmpty);

    await tester.tap(promote);
    await tester.pumpAndSettle();
    await tester.tap(find.text('바꾸기'));
    await tester.pumpAndSettle();
    expect(cloud.calls, ['promote:kid']);
    expect(find.byKey(const ValueKey('family.promote.kid')), findsNothing, reason: '이제 자녀가 아니다');
    expect(find.text('구성원'), findsWidgets);
  });

  testWidgets('관리자나 일반 구성원에게는 어른으로 바꾸기 버튼이 없다', (tester) async {
    for (final role in ['admin', 'member']) {
      final cloud = FakeCloud()..others = [const FamilyMember(userId: 'kid', role: 'child', name: '민지')];
      await _pump(tester, cloud, const FamilyPage(), user: const CloudUser(id: 'u1'), role: role);
      expect(find.byKey(const ValueKey('family.promote.kid')), findsNothing, reason: role);
    }
  });

  testWidgets('주인은 어른 구성원에게 주인을 넘길 수 있고, 자녀에게는 못 넘긴다', (tester) async {
    final cloud = FakeCloud()
      ..others = [
        const FamilyMember(userId: 'p2', role: 'member', name: '지수'),
        const FamilyMember(userId: 'kid', role: 'child', name: '민지'),
      ];
    await _pump(tester, cloud, const FamilyPage(), user: const CloudUser(id: 'u1'), role: 'owner');
    expect(find.byKey(const ValueKey('family.transfer.kid')), findsNothing);
    expect(find.byKey(const ValueKey('family.transfer.u1')), findsNothing, reason: '나에게는 없다');

    await tester.tap(find.byKey(const ValueKey('family.transfer.p2')));
    await tester.pumpAndSettle();
    expect(find.text('지수 님에게 가계부 주인을 넘길까요?'), findsOneWidget);
    await tester.tap(find.text('넘기기'));
    await tester.pumpAndSettle();
    expect(cloud.calls, ['transfer:p2']);
    expect(find.text('지수 님이 이제 가계부 주인입니다'), findsOneWidget);
  });

  testWidgets('주인이 아니면 주인 넘기기 버튼이 없다', (tester) async {
    final cloud = FakeCloud()..others = [const FamilyMember(userId: 'p2', role: 'member', name: '지수')];
    await _pump(tester, cloud, const FamilyPage(), user: const CloudUser(id: 'u1'), role: 'admin');
    expect(find.byKey(const ValueKey('family.transfer.p2')), findsNothing);
  });

  for (final (role, shown) in [('owner', true), ('admin', false), ('member', false), ('child', false), (null, false)]) {
    testWidgets('가계부 초기화는 주인에게만 보인다($role)', (tester) async {
      await _pump(tester, FakeCloud(), const SettingsPage(), user: const CloudUser(id: 'me', email: 'me@example.com'), role: role);
      await tester.drag(find.byType(ListView), const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(find.text('앱 정보'), findsOneWidget);
      expect(find.byKey(const ValueKey('settings.reset')), shown ? findsOneWidget : findsNothing);
    });
  }

  testWidgets('구성원(member)에게는 초대 메뉴가 없다', (tester) async {
    await _pump(tester, FakeCloud(), const FamilyPage(), user: const CloudUser(id: 'u1'), role: 'member');
    expect(find.byKey(const ValueKey('family.inviteChild')), findsNothing);
    expect(find.byKey(const ValueKey('family.joinCode')), findsOneWidget);
  });
}
