import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_book/app/plus.dart';
import 'package:money_book/app/session.dart';
import 'package:money_book/data/providers.dart';
import 'package:money_book/features/account/plus_page.dart';
import 'package:money_book/services/billing.dart';
import 'package:money_book/services/cloud.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../feature_test_helpers.dart';
import 'fake_cloud.dart';

/// 스토어 대신. 사면 서버(가짜)가 바로 Plus 가 된다(웹훅이 반영한 것처럼).
class FakeBilling implements Billing {
  FakeBilling(this.cloud);
  final FakeCloud cloud;
  final calls = <String>[];
  BuyResult result = BuyResult.purchased;
  List<PlanOption> options = const [
    PlanOption(id: '\$rc_monthly', period: PlanPeriod.monthly, price: '₩3,300'),
    PlanOption(id: '\$rc_annual', period: PlanPeriod.annual, price: '₩33,000'),
  ];

  @override
  Future<void> logIn(String userId) async => calls.add('logIn:$userId');
  @override
  Future<void> logOut() async => calls.add('logOut');
  @override
  Future<List<PlanOption>> plans() async => options;
  @override
  Future<BuyResult> buy(PlanOption plan) async {
    calls.add('buy:${plan.id}');
    if (result == BuyResult.purchased) {
      cloud.plus = PlusStatus(premium: true, until: DateTime(2027, 1, 11), store: 'app_store');
    }
    return result;
  }

  @override
  Future<void> restore() async => calls.add('restore');
  @override
  Future<String?> managementUrl() async => null;
}

const _me = CloudUser(id: '11111111-2222-3333-4444-555555555555', email: 'me@example.com');

/// [salesOpen]: 구독 판매가 열린 뒤(유료 전환 후)의 화면을 시험할 때 true(기본). 첫 출시 그대로는 false.
Future<void> _pump(WidgetTester tester, FakeCloud cloud,
    {Billing? billing, CloudUser? user = _me, String? role, bool salesOpen = true}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final db = (await tester.runAsync(() async {
    final dir = await Directory.systemTemp.createTemp('mb_plus');
    addTearDown(() => dir.delete(recursive: true).catchError((_) => dir));
    return openDatabase(directory: dir.path);
  }))!;
  addTearDown(() => tester.runAsync(() => db.close().timeout(const Duration(seconds: 2), onTimeout: () {})));
  tester.view.physicalSize = const Size(400, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      sessionDepsProvider.overrideWithValue(SessionDeps(db: db, cloud: cloud, prefs: prefs)),
      initialSessionProvider.overrideWithValue(SessionState(user == null ? SessionPhase.login : SessionPhase.ready, user: user)),
      repositoryProvider.overrideWithValue(FakeRepo()),
      householdsProvider.overrideWithValue(const AsyncValue.data([])),
      myRoleProvider.overrideWithValue(AsyncValue.data(role)),
      billingProvider.overrideWithValue(billing),
      plusSalesOpenProvider.overrideWithValue(salesOpen),
    ],
    child: const MaterialApp(locale: Locale('ko'), home: PlusPage()),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('무료 사용자: 상품을 사면 Plus 가 켜진다', (tester) async {
    final cloud = FakeCloud();
    final billing = FakeBilling(cloud);
    await _pump(tester, cloud, billing: billing);
    expect(find.text('무료로 쓰고 있습니다'), findsOneWidget);
    expect(find.text('1개월 구독'), findsOneWidget);
    expect(find.text('₩33,000'), findsOneWidget);
    expect(find.text('구매 복원'), findsOneWidget);
    expect(find.text('이용약관'), findsOneWidget);

    await tester.tap(find.text('₩3,300'));
    await tester.pumpAndSettle();
    expect(billing.calls, ['buy:\$rc_monthly']);
    expect(find.text('머니북 Plus를 쓰고 있습니다'), findsOneWidget);
    expect(find.text('1개월 구독'), findsNothing, reason: 'Plus 가 되면 상품 목록은 숨긴다');
  });

  testWidgets('결제 창을 닫으면 아무것도 바뀌지 않는다', (tester) async {
    final cloud = FakeCloud();
    final billing = FakeBilling(cloud)..result = BuyResult.cancelled;
    await _pump(tester, cloud, billing: billing);
    await tester.tap(find.text('₩33,000'));
    await tester.pumpAndSettle();
    expect(find.text('무료로 쓰고 있습니다'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('구매 복원', (tester) async {
    final cloud = FakeCloud();
    final billing = FakeBilling(cloud);
    await _pump(tester, cloud, billing: billing);
    await tester.tap(find.byKey(const ValueKey('plus.restore')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 12));  // 산 것이 없으면 서버 반영을 잠깐 기다렸다가 안내한다
    await tester.pump();
    expect(billing.calls, ['restore']);
    expect(find.text('구매 내역을 다시 확인했습니다'), findsOneWidget);
    expect(find.text('무료로 쓰고 있습니다'), findsOneWidget);
  });

  testWidgets('다른 스토어에서 산 구독은 거기서 관리하라고 알린다', (tester) async {
    final cloud = FakeCloud()..plus = PlusStatus(premium: true, until: DateTime(2027, 3, 1), store: 'play_store');
    await _pump(tester, cloud, billing: FakeBilling(cloud));
    expect(find.text('머니북 Plus를 쓰고 있습니다'), findsOneWidget);
    if (!Platform.isAndroid) expect(find.text('구독은 산 곳(Google Play)에서 관리합니다'), findsOneWidget);
  });

  testWidgets('쿠폰 평생 Plus 는 관리 버튼이 없다', (tester) async {
    final cloud = FakeCloud()..plus = const PlusStatus(premium: true, lifetime: true);
    await _pump(tester, cloud, billing: FakeBilling(cloud));
    expect(find.text('평생 이용'), findsOneWidget);
    expect(find.byKey(const ValueKey('plus.manage')), findsNothing);
  });

  testWidgets('이 기기에 스토어 결제가 없으면 살 수 없다고만 알린다', (tester) async {
    await _pump(tester, FakeCloud());
    expect(find.text('이 기기에서는 구독할 수 없습니다. 휴대폰 앱에서 구독해 주세요.'), findsOneWidget);
    expect(find.text('구매 복원'), findsNothing);
  });

  testWidgets('자녀 계정은 살 수 없다', (tester) async {
    final cloud = FakeCloud();
    await _pump(tester, cloud, billing: FakeBilling(cloud), role: 'child');
    expect(find.text('자녀 계정에서는 구독할 수 없습니다'), findsOneWidget);
    expect(find.text('1개월 구독'), findsNothing);
  });

  testWidgets('로그인하지 않았으면 로그인부터', (tester) async {
    final cloud = FakeCloud();
    await _pump(tester, cloud, billing: FakeBilling(cloud), user: null);
    expect(find.byKey(const ValueKey('plus.login')), findsOneWidget);
    expect(find.text('1개월 구독'), findsNothing);
  });

  testWidgets('첫 출시: 구독을 팔지 않는다(무료 기간 안내만)', (tester) async {
    final cloud = FakeCloud();
    final billing = FakeBilling(cloud);
    await _pump(tester, cloud, billing: billing, salesOpen: false);
    expect(find.byKey(const ValueKey('plus.free')), findsOneWidget);
    expect(find.byKey(const ValueKey('plus.freeUntil')), findsOneWidget);
    expect(find.text('구독'), findsNothing);
    expect(find.text('1개월 구독'), findsNothing);
    expect(find.byKey(const ValueKey('plus.restore')), findsNothing);
  });

  testWidgets('Plus 기능이 2027년 6월까지 무료라고 알린다(로그인 전에도)', (tester) async {
    final cloud = FakeCloud();
    await _pump(tester, cloud, billing: FakeBilling(cloud), user: null);
    expect(find.byKey(const ValueKey('plus.freeUntil')), findsOneWidget);
  });

  group('키 고르기', () {
    String? key({bool android = false, bool dev = false, String apple = '', String google = '', String test = ''}) =>
        BillingConfig.keyFor(isAndroid: android, isDev: dev, apple: apple, google: google, test: test);

    test('플랫폼별 공개 키', () {
      expect(key(apple: 'appl_x', google: 'goog_y'), 'appl_x');
      expect(key(android: true, apple: 'appl_x', google: 'goog_y'), 'goog_y');
      expect(key(apple: ''), isNull);
    });
    test('시험 키는 개발용 앱에서만', () {
      expect(key(dev: true, apple: 'appl_x', test: 'test_z'), 'test_z');
      expect(key(apple: 'appl_x', test: 'test_z'), 'appl_x');
      expect(key(apple: 'test_z'), isNull, reason: '운영에 시험 키가 잘못 들어가도 쓰지 않는다');
    });
  });

  group('서버 상태 읽기', () {
    test('구독', () {
      final s = PlusStatus.fromJson({'premium': true, 'premium_until': '2027-01-11T00:00:00+00:00', 'premium_store': 'app_store', 'no_ads': false});
      expect(s.premium, isTrue);
      expect(s.until, DateTime.utc(2027, 1, 11).toLocal());
      expect(s.store, 'app_store');
      expect(s.lifetime, isFalse);
    });
    test('평생', () {
      final s = PlusStatus.fromJson({'premium': true, 'premium_until': 'infinity', 'premium_store': null, 'no_ads': true});
      expect(s.lifetime, isTrue);
      expect(s.until, isNull);
      expect(s.noAds, isTrue);
    });
    test('이상한 값은 무료', () {
      expect(PlusStatus.fromJson(null).premium, isFalse);
      expect(PlusStatus.fromJson('x').premium, isFalse);
    });
  });
}
