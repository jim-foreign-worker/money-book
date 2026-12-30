import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_book/core/currency_code.dart';
import 'package:money_book/core/local_day.dart';
import 'package:money_book/core/records.dart';
import 'package:money_book/data/models.dart';
import 'package:money_book/data/repository.dart';
import 'package:money_book/features/transactions/ledger_tabs.dart';
import 'package:money_book/features/transactions/message_paste_page.dart';
import 'package:money_book/features/transactions/transaction_editor.dart';
import 'package:money_book/features/transactions/transactions_page.dart';
import 'package:money_book/ui/components.dart';
import 'package:money_book/ui/day_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'feature_test_helpers.dart';

/// 빠르게 적기: 이름으로 찾아 고르기, 내용 자동완성과 분류, 저장하고 계속, 날짜 한 번에, + 단추, 위쪽 알림.
void main() {
  const phone = Size(400, 900);
  final today = LocalDay.today();

  Future<(FakeRepo, String food, String etc)> ledger() async {
    final repo = FakeRepo();
    await repo.saveAccount(name: 'Techcombank 체크카드', kind: AccountKind.bank, currency: CurrencyCode.vnd, openingBalance: d('0'));
    await repo.saveAccount(name: '기업은행', kind: AccountKind.bank, currency: CurrencyCode.krw, openingBalance: d('0'));
    final food = repo.categories.firstWhere((c) => c.name == '식비').id;
    final etc = repo.categories.firstWhere((c) => c.name == '기타' && c.kind == TransactionKind.expense).id;
    Future<void> spent(String content, String? category, int times) async {
      for (var i = 0; i < times; i++) {
        await repo.saveTransaction(TxnDraft(
            day: today, kind: TransactionKind.expense, amount: d('100'), accountId: repo.accounts.first.id, content: content, categoryId: category));
      }
    }

    await spent('오토트래커 거치대', etc, 9);
    await spent('커스터드', food, 1);
    await spent('커피', food, 3);
    await spent('커피', etc, 1);
    return (repo, food, etc);
  }

  final content = find.byKey(const Key('editor.content'));
  final amount = find.byKey(const Key('editor.amount'));
  final more = find.byKey(const Key('editor.saveAndContinue'));
  String text(WidgetTester t, Finder f) => t.widget<TextField>(f).controller!.text;

  Future<void> key(WidgetTester t, LogicalKeyboardKey k) async {
    await t.sendKeyEvent(k);
    await t.pumpAndSettle();
  }

  testWidgets('자산과 분류를 이름으로 찾아 고른다', (tester) async {
    final (repo, food, _) = await ledger();
    await pumpPage(tester, repo, const TransactionEditorPage(), size: phone);
    await tester.tap(find.text('현금 (KRW)'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('picker.search')), 'tech');
    await tester.pumpAndSettle();
    expect(find.text('기업은행 (KRW)'), findsNothing);
    await tester.testTextInput.receiveAction(TextInputAction.done); // Enter = 맨 위의 것
    await tester.pumpAndSettle();
    expect(find.text('Techcombank 체크카드 (VND)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('editor.category')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('picker.search')), '없는 분류');
    await tester.pumpAndSettle();
    expect(find.text('찾는 이름이 없습니다'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done); // 맞는 것이 없으면 아무 일도 없다
    await tester.enterText(find.byKey(const Key('picker.search')), 'ㅅㅂ');
    await tester.pumpAndSettle();
    await key(tester, LogicalKeyboardKey.arrowDown);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.enterText(amount, '10');
    await tester.pumpAndSettle();
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect((repo.txns.last.accountId, repo.txns.last.categoryId), (repo.accounts[1].id, food));
  });

  testWidgets('내용을 치면 전에 쓴 말이 위에 뜨고, 고르면 분류까지 채워진다', (tester) async {
    final (repo, food, _) = await ledger();
    await pumpPage(tester, repo, const TransactionEditorPage(), size: phone);
    await tester.enterText(content, '커');
    await tester.pumpAndSettle();
    double y(String s) => tester.getCenter(find.text(s, findRichText: true)).dy;
    expect(y('커피') < y('커스터드') && y('커스터드') < y('오토트래커 거치대'), isTrue, reason: '앞에서 맞는 것, 많이 쓴 것부터');
    expect(y('오토트래커 거치대'), lessThan(tester.getTopLeft(content).dy), reason: '칸 위에 뜬다');
    await tester.tap(find.text('커피', findRichText: true));
    await tester.pumpAndSettle();
    expect(text(tester, content), '커피');
    expect(find.text('커스터드', findRichText: true), findsNothing);
    expect(find.descendant(of: find.byKey(const Key('editor.category')), matching: find.text('식비')), findsOneWidget);
    await tester.enterText(amount, '10');
    await tester.pumpAndSettle();
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(repo.txns.last.categoryId, food);
  });

  testWidgets('다른 말로 바꾸면 분류가 되돌아가고, 직접 고른 분류는 바꾸지 않는다', (tester) async {
    final (repo, _, _) = await ledger();
    await pumpPage(tester, repo, const TransactionEditorPage(), size: phone);
    Finder category(String name) => find.descendant(of: find.byKey(const Key('editor.category')), matching: find.text(name));
    Future<void> type(String s) async {
      await tester.enterText(content, s);
      await tester.pumpAndSettle();
    }

    await type('커피');
    expect(category('식비'), findsOneWidget);
    await type('커피 두 잔');
    expect(category('식비'), findsOneWidget);
    await type('택시');
    expect(category('미분류'), findsOneWidget);
    await tester.tap(find.byKey(const Key('editor.category')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('기타').last);
    await tester.pumpAndSettle();
    await type('커피');
    expect(category('기타'), findsOneWidget);
  });

  testWidgets('자동완성: Enter 는 친 그대로 두고, 화살표로 고른 뒤의 Enter 만 채운다. Esc 는 닫는다', (tester) async {
    final (repo, _, _) = await ledger();
    await pumpPage(tester, repo, const TransactionEditorPage(), size: phone);
    await tester.enterText(content, '커');
    await tester.pumpAndSettle();
    await key(tester, LogicalKeyboardKey.enter);
    expect(text(tester, content), '커');
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.enter);
    expect(text(tester, content), '커피');
    await tester.enterText(content, '커ㅅ');
    await tester.pumpAndSettle();
    expect(find.text('커스터드', findRichText: true), findsOneWidget);
    await key(tester, LogicalKeyboardKey.escape);
    expect(find.text('커스터드', findRichText: true), findsNothing);
    expect(find.byType(TransactionEditorPage), findsOneWidget);
  });

  testWidgets('저장하고 계속: 화면은 그대로, 날짜·자산은 두고 나머지를 비운다', (tester) async {
    final (repo, food, _) = await ledger();
    final before = repo.txns.length, bank = repo.accounts[2].id, day = LocalDay.of(2026, 12, 3)!;
    var saved = 0;
    await pumpPage(tester, repo,
        TransactionEditorPage(prefill: TransactionPrefill(day: day, accountId: bank), onSaved: () => saved++), size: phone);
    expect(tester.widget<OutlinedButton>(more).onPressed, isNull, reason: '금액이 없으면 저장하지 못한다');
    await tester.enterText(content, '커피');
    await tester.enterText(amount, '4000');
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('저장했습니다'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('저장했습니다'), findsNothing);
    expect((text(tester, amount), text(tester, content)), ('', ''));
    expect(tester.widget<TextField>(amount).focusNode!.hasFocus, isTrue);
    await tester.enterText(amount, '1500');
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(saved, 2);
    final added = repo.txns.skip(before).toList();
    expect([for (final t in added) (t.day, t.accountId, t.amount, t.content, t.categoryId)],
        [(day, bank, d('4000'), '커피', food), (day, bank, d('1500'), '', null)]);
  });

  testWidgets('고치는 화면에는 계속 단추가 없다', (tester) async {
    final (repo, _, _) = await ledger();
    await pumpPage(tester, repo, TransactionEditorPage(item: repo.txns.first), size: phone);
    expect(more, findsNothing);
  });

  group('날짜', () {
    LocalDay? picked;
    Future<void> open(WidgetTester tester) async {
      picked = null;
      await pumpPage(tester, FakeRepo(), Scaffold(body: Builder(
        builder: (c) => TextButton(onPressed: () async => picked = await pickDay(c, LocalDay.of(2026, 12, 27)!), child: const Text('열기')),
      )));
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
    }

    testWidgets('누르면 바로 정해진다', (tester) async {
      await open(tester);
      await tester.tap(find.text('15'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(picked, LocalDay.of(2026, 12, 15));
    });

    testWidgets('연도나 달을 바꾸는 동안에는 닫히지 않는다', (tester) async {
      await open(tester);
      for (final year in ['2026', '2025']) {
        await tester.tap(find.byIcon(Icons.arrow_drop_down));
        await tester.pumpAndSettle();
        await tester.tap(find.text(year));
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsOneWidget, reason: year);
      }
      await tester.tap(find.byIcon(Icons.chevron_left));
      await tester.pumpAndSettle();
      await tester.tap(find.text('9'));
      await tester.pumpAndSettle();
      expect(picked, LocalDay.of(2025, 11, 9));
    });

    testWidgets('취소와 직접 입력', (tester) async {
      await open(tester);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      expect(picked, isNull);
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
    });
  });

  group('빠른 입력줄', () {
    final quick = find.widgetWithText(TextField, '커피 4,000원');
    final add = find.byIcon(Icons.add);

    testWidgets('+ 는 쓴 글이 있으면 그 내용으로 연다. 저장하면 입력줄을 비우고 위쪽에 작게 알린다', (tester) async {
      final (repo, food, _) = await ledger();
      await pumpPage(tester, repo, const TransactionsPage(tabs: [LedgerTab.daily]), size: phone);
      await tester.enterText(quick, '커피 4000원');
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect((text(tester, amount), text(tester, content)), ('4,000', '커피'));
      await tester.tap(find.text('저장'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      final notice = tester.getRect(find.text('저장했습니다'));
      expect(notice.bottom, lessThan(kToolbarHeight), reason: '제목 줄 안에서 끝난다');
      expect(find.byType(SnackBar), findsNothing);
      await tester.pumpAndSettle();
      expect(repo.txns.last.categoryId, food);
      expect(find.text('커피 4000원'), findsNothing);
    });

    testWidgets('+ 는 쓴 글이 없으면 빈 화면을 연다', (tester) async {
      final (repo, _, _) = await ledger();
      await pumpPage(tester, repo, const TransactionsPage(tabs: [LedgerTab.daily]), size: phone);
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect((text(tester, amount), text(tester, content)), ('', ''));
    });

    void copied(WidgetTester tester, String text) {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => call.method == 'Clipboard.getData' ? {'text': text} : null);
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    }

    const message = '[Web발신]\n신한카드(1234)승인 홍*동 4,500원 일시불 12/05 12:30 스타벅스';
    for (final (name, text, page) in [
      ('한 건이면 바로 입력 화면', message, TransactionEditorPage),
      ('여러 건이면 모아서 붙여넣기', '$message\n\n${message.replaceAll('4,500', '9,000')}', MessagePastePage),
      ('비어 있으면 모아서 붙여넣기', '', MessagePastePage),
    ]) {
      testWidgets('붙여넣기 단추 하나로: $name', (tester) async {
        SharedPreferences.setMockInitialValues({});
        copied(tester, text);
        final (repo, _, _) = await ledger();
        await pumpPage(tester, repo, const TransactionsPage(tabs: [LedgerTab.daily]), size: phone);
        await tester.tap(find.byIcon(Icons.content_paste));
        await tester.pumpAndSettle();
        expect(find.byType(page), findsOneWidget);
      });
    }

    testWidgets('영수증은 아래 입력줄에 있고 고를 곳을 보여 준다', (tester) async {
      final (repo, _, _) = await ledger();
      await pumpPage(tester, repo, const TransactionsPage(tabs: [LedgerTab.daily]), size: phone);
      final icon = find.byType(ReceiptCameraIcon);
      expect(find.descendant(of: find.byType(AppBar), matching: icon), findsNothing);
      expect(tester.getCenter(icon).dy, moreOrLessEquals(tester.getCenter(add).dy, epsilon: 2));
      await tester.tap(icon);
      await tester.pumpAndSettle();
      expect(find.text('사진에서 선택'), findsOneWidget);
    });

    testWidgets('계속 입력으로 저장하고 그냥 닫아도 입력줄이 비워진다', (tester) async {
      final (repo, _, _) = await ledger();
      await pumpPage(tester, repo, const TransactionsPage(tabs: [LedgerTab.daily]), size: phone);
      await tester.enterText(quick, '커피 4000원');
      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.tap(more);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(find.text('커피 4000원'), findsNothing);
    });
  });
}
