import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_book/core/currency_code.dart';
import 'package:money_book/core/local_day.dart';
import 'package:money_book/core/records.dart';
import 'package:money_book/data/models.dart';
import 'package:money_book/data/repository.dart';
import 'package:money_book/features/accounts/accounts_page.dart';
import 'package:money_book/features/accounts/balance_adjust.dart';
import 'package:money_book/features/accounts/card_prepay.dart';
import 'package:money_book/ui/components.dart';

import 'feature_test_helpers.dart';

void main() {
  testWidgets('종류별 묶음·총자산·부채·개인 계좌', (tester) async {
    final repo = FakeRepo();
    final cash = repo.accounts.single;
    await repo.saveAccount(name: '카드', kind: AccountKind.creditCard, currency: CurrencyCode.krw, openingBalance: d('-30000'));
    await repo.saveAccount(name: '비상금', kind: AccountKind.bank, currency: CurrencyCode.krw, openingBalance: d('100000'), isPrivate: true);
    await repo.saveTransaction(TxnDraft(day: LocalDay.today(), kind: TransactionKind.income, amount: d('5000'), accountId: cash.id));

    await pumpPage(tester, repo, const AccountsPage());
    expect(find.text('카드'), findsOneWidget);
    expect(find.text('비상금'), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
    expect(find.text('부채'), findsWidgets);
    // 5,000 + 100,000 − 30,000
    expect(find.text('₩75,000'), findsOneWidget);
  });

  testWidgets('숨긴 계좌는 메뉴로 감출 수 있다', (tester) async {
    final repo = FakeRepo();
    await repo.saveAccount(name: '옛 통장', kind: AccountKind.bank, currency: CurrencyCode.krw, openingBalance: d('0'), isHidden: true);
    await pumpPage(tester, repo, const AccountsPage());
    expect(find.text('옛 통장'), findsNothing, reason: '맨 아래에 접혀 있다');
    await tester.tap(find.byKey(const Key('accounts.hidden')));
    await tester.pumpAndSettle();
    expect(find.text('옛 통장'), findsOneWidget);
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<String>, '숨긴 계좌 보기'));
    await tester.pumpAndSettle();
    expect(find.text('옛 통장'), findsNothing);
  });

  testWidgets('계좌 추가', (tester) async {
    final repo = FakeRepo();
    await pumpPage(tester, repo, const AccountsPage());

    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('accountEditor.name')), '월급통장');
    await tester.enterText(find.byKey(const Key('accountEditor.opening')), '1,000');
    await tester.pump();
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();

    expect(repo.accounts.firstWhere((a) => a.name == '월급통장').openingBalance, d('1000'));
    expect(find.text('월급통장'), findsOneWidget);
  });

  testWidgets('거래 없는 계좌는 삭제, 거래가 있으면 안내만', (tester) async {
    final repo = FakeRepo();
    final cash = repo.accounts.single;
    final spare = await repo.saveAccount(name: '빈 통장', kind: AccountKind.bank, currency: CurrencyCode.krw, openingBalance: d('0'));
    await repo.saveTransaction(TxnDraft(day: LocalDay.today(), kind: TransactionKind.expense, amount: d('100'), accountId: cash.id));
    await pumpPage(tester, repo, const AccountsPage());

    await tester.tap(find.text('현금').last);
    await tester.pumpAndSettle();
    expect(find.text('계좌 삭제'), findsNothing);
    expect(find.text('거래가 있는 계좌는 삭제할 수 없습니다. 대신 숨기기를 쓰세요.'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    await tester.tap(find.text('빈 통장'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('계좌 삭제'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();
    expect(repo.accounts.any((a) => a.id == spare), isFalse);
  });

  testWidgets('편집 모드: 순서 손잡이·숨기기·삭제(거래 있으면 안내만)', (tester) async {
    final repo = FakeRepo();
    final cash = repo.accounts.single;
    await repo.saveTransaction(TxnDraft(day: LocalDay.today(), kind: TransactionKind.expense, amount: d('100'), accountId: cash.id));
    final spare = await repo.saveAccount(name: '빈 통장', kind: AccountKind.bank, currency: CurrencyCode.krw, openingBalance: d('0'));
    await pumpPage(tester, repo, const AccountsPage());
    expect(find.byIcon(Icons.edit_square), findsNothing);

    await tester.tap(find.byKey(const Key('accounts.edit')));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.drag_handle), findsNWidgets(2));
    expect(find.byIcon(Icons.remove_circle), findsNWidgets(2));

    // 숨기기
    await tester.tap(find.byIcon(Icons.visibility_outlined).last);
    await tester.pumpAndSettle();
    expect(repo.accounts.firstWhere((a) => a.id == spare).isHidden, isTrue);

    // 거래 있는 현금은 지우지 않는다
    await tester.tap(find.byIcon(Icons.remove_circle).first);
    await tester.pumpAndSettle();
    expect(find.text('거래가 있는 계좌는 삭제할 수 없습니다. 대신 숨기기를 쓰세요.'), findsOneWidget);
    expect(repo.accounts.any((a) => a.id == cash.id), isTrue);

    // 빈 통장은 확인 후 삭제
    await tester.tap(find.byIcon(Icons.remove_circle).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();
    expect(repo.accounts.any((a) => a.id == spare), isFalse);

    await tester.tap(find.byKey(const Key('accounts.doneEditing')));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.drag_handle), findsNothing);
  });

  testWidgets('편집 모드: 계좌를 다른 그룹 머리글 아래로 끌면 그 그룹으로 옮겨진다', (tester) async {
    final repo = FakeRepo();
    final trip = await repo.saveGroup(name: '여행');
    final tcb = await repo.saveAccount(name: 'TCB 체크', kind: AccountKind.bank, currency: CurrencyCode.krw, openingBalance: d('0'));
    await pumpPage(tester, repo, const AccountsPage(), size: const Size(500, 2400));
    await tester.tap(find.byKey(const Key('accounts.edit')));
    await tester.pumpAndSettle();

    // 비어 있는 그룹도 머리글이 보여야 그리로 옮길 수 있다.
    expect(find.byKey(const ValueKey('section.kind.checkCard')), findsOneWidget);
    expect(find.byKey(ValueKey('section.group.$trip')), findsOneWidget);

    ReorderableListView list() => tester.widget(find.byType(ReorderableListView));
    int indexOf(Key key) => rowIndex(tester, key);
    // 놓을 자리(옮긴 뒤 위치)는 체크카드 머리글 바로 뒤.
    Future<void> dropAfter(Key header) async {
      final from = indexOf(ValueKey(tcb));
      final at = indexOf(header);
      list().onReorderItem!(from, from < at ? at : at + 1);
      await tester.pumpAndSettle();
    }

    // 체크카드는 연결 계좌가 있어야 하므로 편집기가 열리고, 닫으면 바뀌지 않는다.
    await dropAfter(const ValueKey('section.kind.checkCard'));
    expect(find.byKey(const Key('accountEditor.linkNeeded')), findsOneWidget);
    await tester.tap(find.byTooltip('취소'));
    await tester.pumpAndSettle();
    expect(repo.accounts.firstWhere((x) => x.id == tcb).kind, AccountKind.bank);

    await repo.setPaymentAccount(tcb, repo.accounts.firstWhere((x) => x.name == '현금').id);
    await tester.pumpAndSettle();
    await dropAfter(const ValueKey('section.kind.checkCard'));
    var a = repo.accounts.firstWhere((x) => x.id == tcb);
    expect(a.kind, AccountKind.checkCard);
    expect(a.groupId, isNull);
    expect(indexOf(ValueKey(tcb)), indexOf(const ValueKey('section.kind.checkCard')) + 1);

    // 내 그룹으로 옮기면 종류는 그대로 두고 그룹만 바뀐다.
    await dropAfter(ValueKey('section.group.$trip'));
    a = repo.accounts.firstWhere((x) => x.id == tcb);
    expect(a.groupId, trip);
    expect(a.kind, AccountKind.checkCard);

    // 기본 그룹으로 돌아오면 내 그룹에서 빠진다.
    await dropAfter(const ValueKey('section.kind.bank'));
    a = repo.accounts.firstWhere((x) => x.id == tcb);
    expect(a.groupId, isNull);
    expect(a.kind, AccountKind.bank);

    // 같은 그룹 안 순서 바꾸기는 종류를 건드리지 않는다.
    final cash = repo.accounts.firstWhere((x) => x.name == '현금').id;
    list().onReorderItem!(indexOf(ValueKey(cash)), indexOf(ValueKey(cash)));
    await tester.pumpAndSettle();
    expect(repo.accounts.firstWhere((x) => x.id == cash).kind, AccountKind.cash);
  });

  testWidgets('순서 바꾸기: 위·아래 화살표로 그룹 안에서 옮긴다', (tester) async {
    final repo = FakeRepo();
    Future<String> bank(String name) => repo.saveAccount(name: name, kind: AccountKind.bank, currency: CurrencyCode.krw, openingBalance: d('0'));
    final a = await bank('가은행'), b = await bank('나은행'), c = await bank('다은행');
    await pumpPage(tester, repo, const AccountsPage(), size: const Size(375, 2400));
    await tester.longPress(find.text('가은행')); // 길게 눌러도 편집 모드
    await tester.pumpAndSettle();
    List<String> order() => ([...repo.accounts]..sort((x, y) => x.sortOrder.compareTo(y.sortOrder)))
        .where((x) => x.kind == AccountKind.bank).map((x) => x.id).toList();
    IconButton button(String dir, String id) => tester.widget(find.byKey(ValueKey('accounts.$dir.$id')));

    expect(button('up', a).onPressed, isNull, reason: '그룹 맨 위');
    expect(button('down', c).onPressed, isNull, reason: '그룹 맨 아래');
    await tester.tap(find.byKey(ValueKey('accounts.up.$c')));
    await tester.pumpAndSettle();
    expect(order(), [a, c, b]);
    await tester.tap(find.byKey(ValueKey('accounts.down.$a')));
    await tester.pumpAndSettle();
    expect(order(), [c, a, b]);
    expect(repo.accounts.where((x) => [a, b, c].contains(x.id)).every((x) => x.kind == AccountKind.bank), isTrue);
  });

  testWidgets('편집 모드: 신용카드를 은행으로 옮기면 결제 계좌가 지워진다', (tester) async {
    final repo = FakeRepo();
    final bank = await repo.saveAccount(name: '생활비', kind: AccountKind.bank, currency: CurrencyCode.krw, openingBalance: d('0'));
    final card = await repo.saveAccount(name: '신한카드', kind: AccountKind.creditCard, currency: CurrencyCode.krw, openingBalance: d('0'));
    await repo.setPaymentAccount(card, bank);
    await pumpPage(tester, repo, const AccountsPage(), size: const Size(500, 2400));
    await tester.tap(find.byKey(const Key('accounts.edit')));
    await tester.pumpAndSettle();

    final list = tester.widget<ReorderableListView>(find.byType(ReorderableListView));
    final from = rowIndex(tester, ValueKey(card));
    final to = rowIndex(tester, const ValueKey('section.kind.bank')) + 1;
    list.onReorderItem!(from, to);
    await tester.pumpAndSettle();
    final a = repo.accounts.firstWhere((x) => x.id == card);
    expect(a.kind, AccountKind.bank);
    expect(a.paymentAccountId, isNull);
  });

  testWidgets('계좌를 누르면 상세에서 현재 잔액을 눌러 잔액 수정', (tester) async {
    final repo = FakeRepo();
    final cash = repo.accounts.single;
    await repo.saveTransaction(TxnDraft(day: LocalDay.today(), kind: TransactionKind.income, amount: d('5000'), accountId: cash.id));
    await pumpPage(tester, repo, const AccountsPage());

    await tester.tap(find.text('현금').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('accountEditor.balance')), findsOneWidget);
    await tester.tap(find.byKey(const Key('accountEditor.balance')));
    await tester.pumpAndSettle();
    expect(find.byType(BalanceAdjustPage), findsOneWidget);

    // 기록 없이 맞춘 뒤 상세에서 저장해도 새 시작 잔액이 유지된다
    await tester.enterText(find.byKey(const Key('balanceAdjust.target')), '12,000');
    await tester.pump();
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('기록 없이 잔액만 맞추기'));
    await tester.pumpAndSettle();
    expect(find.byType(BalanceAdjustPage), findsNothing);
    expect(repo.accounts.single.openingBalance, d('7000'));
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(repo.accounts.single.openingBalance, d('7000'));
  });

  testWidgets('잔액 수정: 기록 없이 시작 잔액만 맞추기', (tester) async {
    final repo = FakeRepo();
    final cash = repo.accounts.single;
    await pumpPage(tester, repo, BalanceAdjustPage(account: cash, currentBalance: d('0')));

    await tester.enterText(find.byKey(const Key('balanceAdjust.target')), '12,000');
    await tester.pump();
    expect(find.text('지출·수입으로 기록할 때'), findsOneWidget);
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(find.text('잔액이 ₩12,000 늘어납니다'), findsOneWidget);
    await tester.tap(find.text('기록 없이 잔액만 맞추기'));
    await tester.pumpAndSettle();

    expect(repo.accounts.single.openingBalance, d('12000'));
    expect(repo.txns, isEmpty);
  });

  testWidgets('잔액 수정: 지출로 기록(기본 분류 기타)', (tester) async {
    final repo = FakeRepo();
    final cash = repo.accounts.single;
    await pumpPage(tester, repo, BalanceAdjustPage(account: cash, currentBalance: d('10000')));

    await tester.enterText(find.byKey(const Key('balanceAdjust.target')), '7500');
    await tester.pump();
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('지출로 기록'));
    await tester.pumpAndSettle();

    final t = repo.txns.single;
    expect(t.kind, TransactionKind.expense);
    expect(t.amount, d('2500'));
    final etc = repo.categories.firstWhere((c) => c.kind == TransactionKind.expense && c.name == '기타');
    expect(t.categoryId, etc.id);
    expect(t.content, '잔액 수정');
  });

  group('그룹', () {
    test('기본 그룹 11개, 부채·카드 구분, 예전 부동산은 기타로', () {
      expect(AccountKind.values.length, 11);
      expect(AccountKind.fromName('realEstate'), AccountKind.other);
      expect(AccountKind.fromName('nonsense'), AccountKind.bank);
      expect([for (final k in AccountKind.values) if (k.isLiability) k],
          [AccountKind.creditCard, AccountKind.overdraft, AccountKind.loan]);
      expect(AccountKind.prepaidCard.isCard, isTrue);
    });

    test('묶음 순서: 기본 그룹 → 내 그룹 → 기타, 지운 그룹의 계좌는 종류로', () async {
      final repo = FakeRepo();
      await repo.saveGroup(name: '여행');
      final trip = repo.groups.single;
      final sections = allSections([trip]);
      expect(sections.first, const KindSection(AccountKind.cash));
      expect(sections[sections.length - 2], CustomSection(trip));
      expect(sections.last, const KindSection(AccountKind.other));
      final id = await repo.saveAccount(name: '여행 통장', kind: AccountKind.bank, currency: CurrencyCode.krw, openingBalance: d('0'), groupId: trip.id);
      final account = repo.accounts.firstWhere((a) => a.id == id);
      expect(sectionOf(account, [trip]), CustomSection(trip));
      expect(sectionOf(account, const []), const KindSection(AccountKind.bank));
    });

    testWidgets('내 그룹에 넣은 계좌는 그 그룹 아래, 종류는 부제로', (tester) async {
      final repo = FakeRepo();
      final g = await repo.saveGroup(name: '제주 여행');
      await repo.saveAccount(name: '여행 통장', kind: AccountKind.bank, currency: CurrencyCode.krw, openingBalance: d('0'), groupId: g);
      await repo.saveAccount(name: '마통', kind: AccountKind.overdraft, currency: CurrencyCode.krw, openingBalance: d('-1000'));
      await pumpPage(tester, repo, const AccountsPage());

      expect(find.text('제주 여행'), findsOneWidget);
      expect(find.text('KRW · 은행'), findsOneWidget);
      expect(find.text('마이너스 통장'), findsOneWidget);
      expect(find.text('부채'), findsWidgets);
      expect(find.text('종류별로 보기'), findsNothing);
    });

    testWidgets('계좌 편집기: 그룹 하나로 고르고, 내 그룹이면 종류를 따로 고른다', (tester) async {
      final repo = FakeRepo();
      final g = await repo.saveGroup(name: '제주 여행');
      await pumpPage(tester, repo, const AccountsPage());
      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('accountEditor.name')), '여행 카드');
      expect(find.byKey(const Key('accountEditor.kind')), findsNothing);

      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('제주 여행').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('accountEditor.kind')), findsOneWidget);

      await tester.tap(find.byKey(const Key('accountEditor.kind')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('선불카드').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();

      final saved = repo.accounts.firstWhere((a) => a.name == '여행 카드');
      expect(saved.groupId, g);
      expect(saved.kind, AccountKind.prepaidCard);
    });

    testWidgets('계좌 편집기: 기본 그룹을 고르면 종류가 되고 내 그룹에서 빠진다', (tester) async {
      final repo = FakeRepo();
      final g = await repo.saveGroup(name: '제주 여행');
      await repo.saveAccount(name: '여행 통장', kind: AccountKind.bank, currency: CurrencyCode.krw, openingBalance: d('0'), groupId: g);
      await pumpPage(tester, repo, const AccountsPage());
      await tester.tap(find.text('여행 통장'));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('저축').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();

      final saved = repo.accounts.firstWhere((a) => a.name == '여행 통장');
      expect(saved.groupId, isNull);
      expect(saved.kind, AccountKind.savings);
    });
  });

  group('카드 선결제', () {
    late FakeRepo repo;
    late String bank, card, lunch, coffee, refund;

    Future<void> setUpCard({bool withPayment = true}) async {
      repo = FakeRepo();
      bank = await repo.saveAccount(name: '월급통장', kind: AccountKind.bank, currency: CurrencyCode.krw, openingBalance: d('500000'));
      card = await repo.saveAccount(name: '신한카드', kind: AccountKind.creditCard, currency: CurrencyCode.krw, openingBalance: d('0'));
      if (withPayment) {
        await repo.setPaymentAccount(card, bank);
        await repo.setCardBilling(card, payDay: 14, closeDay: 31, autoPay: false);
      }
      Future<String> use(String what, String amount, [TransactionKind kind = TransactionKind.expense]) => repo.saveTransaction(
          TxnDraft(day: LocalDay.today().addingDays(-6), kind: kind, amount: d(amount), accountId: card, content: what));
      lunch = await use('점심', '12000');
      coffee = await use('커피', '4500');
      refund = await use('환불', '2000', TransactionKind.income);
    }

    Account cardAccount() => repo.accounts.firstWhere((a) => a.id == card);

    testWidgets('내역을 골라 갚으면 합계로 이체를 기록하고, 취소하면 되돌린다', (tester) async {
      await setUpCard();
      await pumpPage(tester, repo, CardPrepayPage(card: cardAccount()), size: const Size(400, 1200));
      expect(find.text('월급통장 · KRW'), findsOneWidget, reason: '정해 둔 결제 계좌');

      await tester.tap(find.byKey(Key('cardPrepay.charge.$lunch')));
      await tester.tap(find.byKey(Key('cardPrepay.charge.$refund')));
      await tester.pump();
      expect(tester.widget<TextField>(find.byKey(const Key('cardPrepay.amount'))).controller!.text, '10,000', reason: '12,000 − 2,000');

      await tester.tap(find.byKey(const Key('cardPrepay.save')));
      await tester.pumpAndSettle();
      final transfer = repo.txns.singleWhere((t) => t.kind == TransactionKind.transfer);
      expect(transfer.accountId, bank);
      expect(transfer.counterAccountId, card);
      expect(transfer.amount, d('10000'));
      expect(transfer.content, '카드 선결제');
      expect(repo.settledBy, {lunch: transfer.id, refund: transfer.id});
      expect(find.byKey(Key('cardPrepay.charge.$lunch')), findsNothing, reason: '갚은 내역은 목록에서 빠진다');
      expect(find.byKey(Key('cardPrepay.charge.$coffee')), findsOneWidget);
      expect(find.textContaining('내역 2건'), findsOneWidget);

      await tester.tap(find.byTooltip('선결제 취소'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(DestructiveButton, '선결제 취소'));
      await tester.pumpAndSettle();
      expect(repo.txns.where((t) => t.kind == TransactionKind.transfer), isEmpty);
      expect(repo.settledBy, isEmpty);
      expect(find.byKey(Key('cardPrepay.charge.$lunch')), findsOneWidget);
    });

    testWidgets('금액만 갚기: 결제 계좌를 고르면 카드에 저장된다', (tester) async {
      await setUpCard(withPayment: false);
      await pumpPage(tester, repo, CardPrepayPage(card: cardAccount()), size: const Size(400, 1200));
      expect(tester.widget<FilledButton>(find.byKey(const Key('cardPrepay.save'))).onPressed, isNull, reason: '결제 계좌 없음');

      await tester.tap(find.text('대금이 빠져나가는 계좌를 고르세요'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('월급통장 · KRW').last);
      await tester.pumpAndSettle();
      expect(repo.paymentOf[card], bank);

      await tester.enterText(find.byKey(const Key('cardPrepay.amount')), '50,000');
      await tester.pump();
      await tester.tap(find.byKey(const Key('cardPrepay.save')));
      await tester.pumpAndSettle();
      expect(repo.txns.singleWhere((t) => t.kind == TransactionKind.transfer).amount, d('50000'));
      expect(repo.settledBy, isEmpty);
    });

    testWidgets('카드 편집 화면: 결제 계좌 고르기와 선결제 열기', (tester) async {
      await setUpCard(withPayment: false);
      await pumpPage(tester, repo, AccountEditorPage(account: cardAccount(), defaultCurrency: CurrencyCode.krw, hasTransactions: true),
          size: const Size(400, 1400));
      await tester.tap(find.text('정하지 않음').first); // 결제 계좌(결제일·마감일 칸도 같은 글자)
      await tester.pumpAndSettle();
      expect(find.text('현금 · KRW'), findsWidgets);
      await tester.tap(find.text('월급통장 · KRW').last);
      await tester.pumpAndSettle();
      expect(tester.widget<TextButton>(find.widgetWithText(TextButton, '저장')).onPressed, isNull, reason: '결제일도 정해야 한다');
      for (final (key, day) in [('payDay', '14일'), ('closeDay', '12일')]) {
        await tester.tap(find.byKey(Key('accountEditor.$key')));
        await tester.pumpAndSettle();
        await tester.tap(find.text(day).last);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();
      expect(repo.paymentOf[card], bank);
    });

    testWidgets('카드 편집 화면에서 선결제 열기', (tester) async {
      await setUpCard();
      await pumpPage(tester, repo, AccountEditorPage(account: cardAccount(), defaultCurrency: CurrencyCode.krw, hasTransactions: true),
          size: const Size(400, 1400));
      expect(find.text('월급통장 · KRW'), findsOneWidget);
      await tester.tap(find.byKey(const Key('accountEditor.prepay')));
      await tester.pumpAndSettle();
      expect(find.text('신한카드 선결제'), findsOneWidget);
    });

    testWidgets('갚은 내역이 없는 이체는 취소 버튼이 없고, 오래된 내역은 따로 연다', (tester) async {
      await setUpCard();
      final old = await repo.saveTransaction(TxnDraft(
          day: LocalDay.today().addingDays(-(prepayRecentDays + 30)), kind: TransactionKind.expense, amount: d('7000'), accountId: card, content: '작년'));
      await repo.saveTransaction(TxnDraft(
          day: LocalDay.today(), kind: TransactionKind.transfer, amount: d('30000'), accountId: bank, counterAccountId: card, content: '대금'));
      await pumpPage(tester, repo, CardPrepayPage(card: cardAccount()), size: const Size(400, 1400));
      expect(find.byTooltip('선결제 취소'), findsNothing, reason: '평소 대금 이체는 여기서 지우지 않는다');
      expect(find.byKey(Key('cardPrepay.charge.$old')), findsNothing);

      await tester.tap(find.text('이전 내역 1건 보기'));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('cardPrepay.charge.$old')), findsOneWidget);
      expect(find.byKey(const Key('cardPrepay.older')), findsNothing);
    });

    testWidgets('보기만 하는 자녀 계좌: 선결제를 열 수 없고 결제 계좌로도 못 고른다', (tester) async {
      await setUpCard();
      final kidBank = await repo.saveAccount(name: '자녀통장', kind: AccountKind.bank, currency: CurrencyCode.krw, openingBalance: d('0'));
      repo.makePrivateOf(kidBank, 'kid');
      await pumpPage(tester, repo, CardPrepayPage(card: cardAccount()), size: const Size(400, 1200));
      await tester.tap(find.text('월급통장 · KRW'));
      await tester.pumpAndSettle();
      expect(find.text('자녀통장 · KRW'), findsNothing);
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();

      repo.makePrivateOf(card, 'kid');
      await pumpPage(tester, repo, AccountEditorPage(account: cardAccount(), defaultCurrency: CurrencyCode.krw, hasTransactions: true),
          size: const Size(400, 1400));
      expect(find.byKey(const Key('accountEditor.prepay')), findsNothing);
    });

    testWidgets('선결제 화면에서 바꾼 결제 계좌를 편집 화면 저장이 덮어쓰지 않는다', (tester) async {
      await setUpCard();
      final other = await repo.saveAccount(name: '생활비통장', kind: AccountKind.bank, currency: CurrencyCode.krw, openingBalance: d('0'));
      await pumpPage(tester, repo, AccountEditorPage(account: cardAccount(), defaultCurrency: CurrencyCode.krw, hasTransactions: true),
          size: const Size(400, 1400));
      await tester.tap(find.byKey(const Key('accountEditor.prepay')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('월급통장 · KRW'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('생활비통장 · KRW').last);
      await tester.pumpAndSettle();
      expect(repo.paymentOf[card], other);
      await tester.tap(find.byTooltip('닫기'));
      await tester.pumpAndSettle();
      expect(find.text('생활비통장 · KRW'), findsOneWidget, reason: '편집 화면도 새 값');
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();
      expect(repo.paymentOf[card], other);
    });

    testWidgets('은행 계좌 편집 화면에는 결제 계좌가 없다', (tester) async {
      await setUpCard();
      await pumpPage(tester, repo, AccountEditorPage(account: repo.accounts.firstWhere((a) => a.id == bank), defaultCurrency: CurrencyCode.krw, hasTransactions: false));
      expect(find.text('결제 계좌'), findsNothing);
      expect(find.byKey(const Key('accountEditor.prepay')), findsNothing);
    });
  });
}

/// 편집 목록(머리글·계좌 한 줄)에서 key 가 몇 번째 줄인지.
int rowIndex(WidgetTester tester, Key key) {
  final list = tester.widget<ReorderableListView>(find.byType(ReorderableListView));
  final context = tester.element(find.byType(ReorderableListView));
  for (var i = 0; i < list.itemCount; i++) {
    if (list.itemBuilder(context, i).key == key) return i;
  }
  return -1;
}
