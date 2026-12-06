import 'dart:io';

import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/core/currency_code.dart';
import 'package:money_book/core/local_day.dart';
import 'package:money_book/core/records.dart';
import 'package:money_book/data/ledger_snapshot.dart';
import 'package:money_book/data/models.dart';
import 'package:money_book/data/repository.dart';
import 'package:money_book/data/schema.dart';
import 'package:powersync/powersync.dart';

void main() {
  late Directory dir;
  late PowerSyncDatabase db;
  late LedgerRepository repo;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('mb');
    db = PowerSyncDatabase(schema: schema, path: '${dir.path}/test.db');
    await db.initialize();
    final household = await LedgerRepository.ensureDefaults(db, baseCurrency: CurrencyCode.krw);
    repo = LedgerRepository(db, household);
  });

  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  test('첫 실행 기본값은 한 번만 만든다', () async {
    final again = await LedgerRepository.ensureDefaults(db, baseCurrency: CurrencyCode.usd);
    expect(again, repo.householdId);
    final accounts = await repo.watchAccounts().first;
    expect(accounts.map((a) => a.name), ['현금']);
    expect(accounts.single.kind, AccountKind.cash);
    final categories = await repo.watchCategories().first;
    expect(categories.where((c) => c.kind == TransactionKind.expense).length, LedgerRepository.defaultExpenseCategories.length);
    expect((await repo.watchHousehold().first).baseCurrency, CurrencyCode.krw);
  });

  test('거래 저장·수정·삭제, 금액은 Decimal 그대로', () async {
    final cash = (await repo.watchAccounts().first).single;
    final day = LocalDay.of(2026, 12, 5)!;
    final id = await repo.saveTransaction(TxnDraft(day: day, kind: TransactionKind.expense, amount: Decimal.parse('8500.5'), accountId: cash.id, content: '김밥', tags: ['점심', '혼밥']));
    var list = await repo.watchTransactions(day, day).first;
    expect(list.single.amount, Decimal.parse('8500.5'));
    expect(list.single.tags, ['점심', '혼밥']);
    await repo.saveTransaction(TxnDraft(day: day, kind: TransactionKind.expense, amount: Decimal.parse('9000'), accountId: cash.id, content: '김밥'), id: id);
    list = await repo.watchTransactions(day, day).first;
    expect(list.single.amount, Decimal.parse('9000'));
    await repo.deleteTransactions([id]);
    expect(await repo.watchTransactions(day, day).first, isEmpty);
  });

  test('거래를 지우면 첨부 기록과 이 기기의 사진 파일도 지운다', () async {
    final cash = (await repo.watchAccounts().first).single;
    final day = LocalDay.of(2026, 12, 5)!;
    final id = await repo.saveTransaction(TxnDraft(day: day, kind: TransactionKind.expense, amount: Decimal.one, accountId: cash.id));
    final image = File('${dir.path}/a.jpg')..writeAsBytesSync([1]);
    final thumb = File('${dir.path}/a_thumb.jpg')..writeAsBytesSync([1]);
    await repo.addAttachment(transactionId: id, imagePath: image.path, thumbPath: thumb.path);
    await repo.deleteTransactions([id]);
    expect((await db.get('SELECT COUNT(*) AS n FROM attachment_files'))['n'], 0);
    expect((await db.get('SELECT COUNT(*) AS n FROM attachments'))['n'], 0);
    expect(image.existsSync(), isFalse);
    expect(thumb.existsSync(), isFalse);
  });

  test('거래가 있는 계좌는 지울 수 없다', () async {
    final card = await repo.saveAccount(name: '카드', kind: AccountKind.creditCard, currency: CurrencyCode.krw, openingBalance: Decimal.zero);
    await repo.saveTransaction(TxnDraft(day: LocalDay.today(), kind: TransactionKind.expense, amount: Decimal.one, accountId: card));
    expect(() => repo.deleteAccount(card), throwsStateError);
  });

  test('예산: 그달 값이 매월 값보다 우선, 0이면 지움', () async {
    final food = (await repo.watchCategories().first).first;
    await repo.setBudget(categoryId: food.id, amount: Decimal.parse('300000'));
    await repo.setBudget(categoryId: food.id, month: const YearMonth(2026, 12), amount: Decimal.parse('500000'));
    var budgets = await repo.budgets();
    expect(budgets.amountFor(const YearMonth(2026, 12), categoryId: food.id), Decimal.parse('500000'));
    expect(budgets.amountFor(const YearMonth(2026, 11), categoryId: food.id), Decimal.parse('300000'));
    expect(budgets.amountFor(const YearMonth(2026, 11)), Decimal.parse('300000'));
    await repo.setBudget(categoryId: food.id, amount: Decimal.zero);
    budgets = await repo.budgets();
    expect(budgets.amountFor(const YearMonth(2026, 11), categoryId: food.id), isNull);
  });

  test('분류를 지우면 거래는 미분류가 된다', () async {
    final cash = (await repo.watchAccounts().first).single;
    final food = (await repo.watchCategories().first).first;
    final id = await repo.saveTransaction(TxnDraft(day: LocalDay.today(), kind: TransactionKind.expense, amount: Decimal.one, accountId: cash.id, categoryId: food.id));
    await repo.deleteCategory(food.id);
    expect((await repo.transaction(id))!.categoryId, isNull);
  });

  test('고정 지출: 밀린 달을 채우고 두 번 돌려도 중복이 없다', () async {
    final cash = (await repo.watchAccounts().first).single;
    await repo.saveRecurringRule(content: '월세', kind: TransactionKind.expense, amount: Decimal.parse('500000'), dayOfMonth: 31,
        start: LocalDay.of(2026, 1, 1)!, accountId: cash.id);
    final today = LocalDay.of(2026, 4, 15)!;
    expect(await generateDueRecurring(repo, today: today), 3); // 1/31, 2/28, 3/31
    expect(await generateDueRecurring(repo, today: today), 0);
    final days = (await repo.transactionsBetween(0, today.dayNumber)).map((t) => t.day.iso).toList()..sort();
    expect(days, ['2026-01-31', '2026-02-28', '2026-03-31']);
  });
}
