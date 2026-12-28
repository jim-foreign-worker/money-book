import 'dart:io';

import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_book/core/money.dart';
import 'package:money_book/core/currency_code.dart';
import 'package:money_book/core/local_day.dart';
import 'package:money_book/core/records.dart';
import 'package:money_book/data/card_bills.dart';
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

  group('가계부 초기화', () {
    final day = LocalDay.of(2026, 12, 5)!;
    Future<String> account(String name, {AccountKind kind = AccountKind.bank}) =>
        repo.saveAccount(name: name, kind: kind, currency: CurrencyCode.krw, openingBalance: Decimal.fromInt(1000));
    Future<String> spend(String accountId, {TransactionKind kind = TransactionKind.expense, String? counter}) => repo.saveTransaction(TxnDraft(
        day: day, kind: kind, amount: Decimal.fromInt(500), accountId: accountId, counterAccountId: counter, content: '기록'));
    Future<int> count(String table) async => (await db.get('SELECT COUNT(*) AS n FROM $table'))['n'] as int;
    Future<void> fill(String bank) async {
      final cash = (await repo.watchAccounts().first).firstWhere((a) => a.name == '현금').id;
      final t = await spend(cash);
      await spend(bank, kind: TransactionKind.transfer, counter: cash);
      await repo.addAttachment(transactionId: t, imagePath: '${dir.path}/a.jpg', thumbPath: '${dir.path}/a_t.jpg');
      await File('${dir.path}/a.jpg').writeAsString('x');
      final category = (await repo.watchCategories().first).first.id;
      await repo.setBudget(categoryId: category, amount: Decimal.fromInt(10000));
      await db.execute(
          'INSERT INTO recurring_rules (id, household_id, account_id, content, kind, amount, day_of_month, start_day_number, is_active) '
          "VALUES (uuid(), ?, ?, '월세', 'expense', '100', 1, ?, 1)",
          [repo.householdId, bank, day.dayNumber]);
      await repo.setManualRate(day: day, base: CurrencyCode.usd, quote: CurrencyCode.krw, rate: Decimal.fromInt(1400));
    }

    test('거래만: 거래·첨부만 지우고 계좌·예산·고정 지출은 남긴다', () async {
      final bank = await account('은행');
      await fill(bank);
      expect(await repo.resettableTransactionCount(), 2);
      await repo.resetLedger(everything: false);
      expect([await count('transactions'), await count('attachments'), await count('attachment_files')], [0, 0, 0]);
      expect(await File('${dir.path}/a.jpg').exists(), isTrue); // 되돌릴 수 있게 남긴다
      expect([await count('accounts'), await count('budgets'), await count('recurring_rules'), await count('exchange_rates')], [2, 1, 1, 1]);
    });

    test('모두: 현금 계좌 하나로 돌아가고 분류와 직접 넣은 환율은 남는다', () async {
      final categories = await count('categories');
      final bank = await account('은행');
      final card = await account('카드', kind: AccountKind.creditCard);
      await repo.setPaymentAccount(card, bank);
      await fill(bank);
      await repo.saveGroup(name: '묶음');
      await repo.resetLedger(everything: true);
      final left = (await repo.watchAccounts().first).single;
      expect([left.name, left.kind, left.openingBalance], ['현금', AccountKind.cash, Decimal.zero]);
      expect([await count('transactions'), await count('budgets'), await count('recurring_rules'), await count('account_groups')], [0, 0, 0, 0]);
      expect([await count('categories'), await count('exchange_rates')], [categories, 1]);
    });

    test('다른 구성원의 개인 계좌 거래와 그 이체 상대 공동 계좌는 남긴다', () async {
      final shared = await account('공동 통장');
      final private = await account('아이 통장');
      await db.execute("UPDATE accounts SET visibility = 'private', owner_id = 'kid' WHERE id = ?", [private]);
      await spend(shared);
      final kids = await spend(private, kind: TransactionKind.transfer, counter: shared);
      expect(await repo.resettableTransactionCount(), 1);
      await repo.resetLedger(everything: true);
      expect((await db.getAll('SELECT id FROM transactions')).map((r) => r['id']), [kids]);
      expect((await repo.watchAccounts().first).map((a) => a.id).toSet(), {shared, private});
    });

    // 되돌린 뒤 비교: 바뀌는 것이 당연한 열(수정 시각, 사진의 새 id·경로)은 뺀다.
    Future<Map<String, List<String>>> dump() async => {
          for (final t in ['accounts', 'account_groups', 'transactions', 'budgets', 'recurring_rules', 'import_batches', 'attachments'])
            t: [
              for (final r in await db.getAll('SELECT * FROM $t'))
                ({...r}..removeWhere((k, _) => k == 'updated_at' || (t == 'attachments' && ['id', 'storage_path', 'thumb_path'].contains(k))))
                    .toString(),
            ]..sort(),
        };

    for (final everything in [false, true]) {
      test('되돌리기: 초기화 전과 똑같아진다(everything: $everything)', () async {
        final bank = await account('은행');
        final card = await account('카드', kind: AccountKind.creditCard);
        await repo.setPaymentAccount(card, bank);
        await fill(bank);
        final group = await repo.saveGroup(name: '묶음');
        await db.execute('UPDATE accounts SET group_id = ? WHERE id = ?', [group, bank]);
        // 선결제: 카드 내역 → 이체, 수수료 → 이체
        final bill = await spend(card), pay = await spend(bank, kind: TransactionKind.transfer, counter: card), fee = await spend(bank);
        await db.execute('UPDATE transactions SET settled_by = ? WHERE id = ?', [pay, bill]);
        await db.execute('UPDATE transactions SET fee_for = ? WHERE id = ?', [pay, fee]);
        final before = await dump();
        await repo.resetLedger(everything: everything);
        expect(await dump(), isNot(before));
        final backup = (await repo.watchResetBackups().first).single;
        expect(backup.transactionCount, 5);
        expect(await repo.restoreReset(backup.id), (restored: 5, skipped: 0));
        expect(await dump(), before);
        expect(await repo.watchResetBackups().first, isEmpty);
        expect(await repo.restoreReset(backup.id), (restored: 0, skipped: 0)); // 두 번 눌러도 겹치지 않는다
        expect(await dump(), before);
        // 사진은 새 이름으로 다시 올린다(서버가 옛 파일을 지운다).
        final photo = await db.get('SELECT f.image_path, f.uploaded, a.id, a.storage_path FROM attachment_files f JOIN attachments a ON a.id = f.id');
        expect([photo['image_path'], photo['uploaded']], ['${dir.path}/a.jpg', null]);
        expect(photo['storage_path'], contains(photo['id']));
      });
    }

    test('되돌리기: 초기화한 뒤 넣은 기록·예산은 그대로 둔다', () async {
      final bank = await account('은행');
      await fill(bank);
      await repo.resetLedger(everything: true);
      final category = (await repo.watchCategories().first).first.id;
      final cash = (await repo.watchAccounts().first).single.id;
      final later = await spend(cash);
      await repo.setBudget(categoryId: category, amount: Decimal.fromInt(777));
      await repo.restoreReset((await repo.watchResetBackups().first).single.id);
      expect((await db.getAll('SELECT id FROM transactions')).map((r) => r['id']), contains(later));
      expect(await count('transactions'), 3);
      expect(await count('accounts'), 3); // 현금(새것, 씀)·현금(옛것)·은행
      expect((await repo.budgets()).single.amount, Decimal.fromInt(777));
    });

    test('되돌리기: 가족이 입력한 것은 내 것으로, 남의 개인 계좌로 간 이체는 건너뛴다', () async {
      final shared = await account('공동 통장'), private = await account('아이 통장');
      await db.execute("UPDATE accounts SET visibility = 'private', owner_id = 'kid' WHERE id = ?", [private]);
      await db.execute("UPDATE accounts SET owner_id = 'mom' WHERE id = ?", [shared]);
      final byMom = await spend(shared);
      await db.execute("UPDATE transactions SET created_by = 'mom'");
      await spend(shared, kind: TransactionKind.transfer, counter: private);
      await repo.resetLedger(everything: true);
      final backup = (await repo.watchResetBackups().first).single;
      expect(await repo.restoreReset(backup.id), (restored: 1, skipped: 1));
      final row = await db.get('SELECT id, created_by FROM transactions');
      expect([row['id'], row['created_by']], [byMom, repo.userId]);
      expect((await db.get('SELECT owner_id FROM accounts WHERE id = ?', [shared]))['owner_id'], repo.userId);
    });

    test('되돌리기 보관: 30일이 지나면 사진 파일까지 지운다, 빈 가계부는 남기지 않는다', () async {
      final bank = await account('은행');
      await fill(bank);
      await repo.resetLedger(everything: false);
      await repo.resetLedger(everything: false); // 지울 것이 없었다
      expect(await repo.watchResetBackups().first, hasLength(1));
      await repo.purgeResetBackups(now: DateTime.now().add(const Duration(days: 29)));
      expect(await count('reset_backups'), 1);
      await repo.purgeResetBackups(now: DateTime.now().add(const Duration(days: 31)));
      expect(await count('reset_backups'), 0);
      expect(await File('${dir.path}/a.jpg').exists(), isFalse);
    });

    test('되돌리기: 앱 폴더가 옮겨져도 같은 이름의 사진을 찾는다', () async {
      final bank = await account('은행');
      await fill(bank);
      await repo.resetLedger(everything: false);
      final moved = await Directory('${dir.path}/moved').create();
      await File('${dir.path}/a.jpg').rename('${moved.path}/a.jpg');
      await repo.restoreReset((await repo.watchResetBackups().first).single.id, photoFolder: moved.path);
      expect((await db.get('SELECT image_path FROM attachment_files'))['image_path'], '${moved.path}/a.jpg');
    });

    test('다른 가계부는 건드리지 않는다', () async {
      final cash = (await repo.watchAccounts().first).single.id;
      await db.execute("INSERT INTO households (id, name, base_currency, owner_id) VALUES ('h2', '여행', 'KRW', 'local')");
      await db.execute("INSERT INTO accounts (id, household_id, name, kind, currency, opening_balance, visibility, owner_id) "
          "VALUES ('a2', 'h2', '여행 통장', 'bank', 'KRW', '0', 'shared', 'local')");
      final other = LedgerRepository(db, 'h2');
      await other.saveTransaction(TxnDraft(day: day, kind: TransactionKind.expense, amount: Decimal.one, accountId: 'a2', content: '여행'));
      await spend(cash);
      await repo.resetLedger(everything: true);
      expect((await db.getAll('SELECT household_id FROM transactions')).map((r) => r['household_id']), ['h2']);
      expect((await other.watchAccounts().first).single.id, 'a2');
    });
  });

  test('해외 결제: 외화와 청구 전 표시를 저장하고, 청구 금액으로 확정한다', () async {
    final cash = (await repo.watchAccounts().first).single;
    final day = LocalDay.of(2026, 12, 1)!, usd = Money(Decimal.parse('50.25'), CurrencyCode.usd);
    TxnDraft draft({TransactionKind kind = TransactionKind.expense, Money? original, String? to}) => TxnDraft(
        day: day, kind: kind, amount: Decimal.parse('69000'), accountId: cash.id, counterAccountId: to, original: original, billingPending: true);
    final id = await repo.saveTransaction(draft(original: usd));
    final plain = await repo.saveTransaction(draft());
    expect((await repo.transaction(plain))!.billingPending, isFalse, reason: '외화가 없으면 청구 전도 없다');
    final saved = (await repo.watchBillingPending().first).single;
    expect((saved.id, saved.original, saved.amount), (id, usd, Decimal.parse('69000')));

    await repo.confirmBilling(id, Decimal.parse('70430'));
    expect(await repo.watchBillingPending().first, isEmpty);
    final done = (await repo.transaction(id))!;
    expect((done.amount, done.original, done.billingPending), (Decimal.parse('70430'), usd, false));

    // 이체로 바꾸면 외화 기록은 남지 않는다.
    final other = await repo.saveAccount(
        name: '통장', kind: AccountKind.bank, currency: CurrencyCode.krw, openingBalance: Decimal.zero);
    await repo.saveTransaction(draft(kind: TransactionKind.transfer, original: usd, to: other), id: id);
    expect((await repo.db.get('SELECT original_amount, original_currency, billing_pending FROM transactions WHERE id = ?', [id])).values,
        [null, null, 0]);
  });

  test('환급 예정: 지출에만 표시, 목록은 오래된 것부터, 풀거나 지우면 빠진다', () async {
    final cash = (await repo.watchAccounts().first).single;
    final d1 = LocalDay.of(2026, 12, 1)!, d2 = LocalDay.of(2026, 12, 3)!;
    final late = await repo.saveTransaction(
        TxnDraft(day: d2, kind: TransactionKind.expense, amount: Decimal.parse('1500'), accountId: cash.id, content: '택시', refundPending: true));
    final early = await repo.saveTransaction(
        TxnDraft(day: d1, kind: TransactionKind.expense, amount: Decimal.parse('1400'), accountId: cash.id, content: '버스', refundPending: true));
    final plain = await repo.saveTransaction(TxnDraft(day: d1, kind: TransactionKind.expense, amount: Decimal.parse('10'), accountId: cash.id));
    // 수입으로 저장하면 표시는 남지 않는다.
    final income = await repo.saveTransaction(
        TxnDraft(day: d1, kind: TransactionKind.income, amount: Decimal.parse('5'), accountId: cash.id, refundPending: true));
    expect((await repo.watchRefundPending().first).map((t) => t.id), [early, late]);
    expect((await repo.transaction(plain))!.refundPending, isFalse);
    expect((await repo.transaction(income))!.refundPending, isFalse);
    await repo.setRefundPending(income, true);
    expect((await repo.transaction(income))!.refundPending, isFalse, reason: '수입에는 켜지지 않는다');

    // 수정 화면에서 지출을 수입으로 바꾸면 표시가 풀린다.
    await repo.saveTransaction(
        TxnDraft(day: d2, kind: TransactionKind.income, amount: Decimal.parse('1500'), accountId: cash.id, refundPending: true), id: late);
    expect((await repo.watchRefundPending().first).map((t) => t.id), [early]);

    await repo.setRefundPending(plain, true);
    await repo.setRefundPending(early, false);
    expect((await repo.watchRefundPending().first).map((t) => t.id), [plain]);
    await repo.deleteTransactions([plain]);
    expect(await repo.watchRefundPending().first, isEmpty);
  });

  test('환전 이체: 고시 환율을 남기고, 수수료는 딸린 지출로 저장·수정·삭제', () async {
    final cash = (await repo.watchAccounts().first).single;
    final usd = await repo.saveAccount(name: '달러 통장', kind: AccountKind.bank, currency: CurrencyCode.usd, openingBalance: Decimal.parse('1000'));
    final day = LocalDay.of(2026, 12, 5)!;
    final t = await repo.saveTransaction(TxnDraft(
        day: day, kind: TransactionKind.transfer, amount: Decimal.parse('100'), accountId: usd, counterAccountId: cash.id,
        incomingAmount: Decimal.parse('137000'), quotedRate: Decimal.parse('1385.5'), quotedRateUnit: CurrencyCode.usd));
    var saved = (await repo.transaction(t))!;
    expect(saved.quotedRate, Decimal.parse('1385.5'));
    expect(saved.quotedRateUnit, CurrencyCode.usd);

    await repo.setTransferFee(t, amount: Decimal.parse('2'), accountId: usd, day: day, content: '환전 수수료');
    var fee = (await repo.feeOf(t))!;
    expect(fee.kind, TransactionKind.expense);
    expect(fee.amount, Decimal.parse('2'));
    expect(fee.accountId, usd);

    // 수정하면 같은 행을 고친다(두 개가 되지 않는다).
    await repo.setTransferFee(t, amount: Decimal.parse('1500'), accountId: cash.id, day: day);
    expect((await repo.watchTransactions(day, day).first).where((x) => x.feeFor == t).length, 1);
    fee = (await repo.feeOf(t))!;
    expect((fee.amount, fee.accountId), (Decimal.parse('1500'), cash.id));

    // 0이면 지운다.
    await repo.setTransferFee(t, amount: Decimal.zero, accountId: cash.id, day: day);
    expect(await repo.feeOf(t), isNull);

    // 이체를 지우면 수수료도 지워진다.
    await repo.setTransferFee(t, amount: Decimal.parse('3'), accountId: usd, day: day);
    await repo.deleteTransactions([t]);
    expect(await repo.watchTransactions(day, day).first, isEmpty);

    // 이체를 지출로 바꾸면 환율과 수수료가 빠진다.
    final t2 = await repo.saveTransaction(TxnDraft(
        day: day, kind: TransactionKind.transfer, amount: Decimal.parse('10'), accountId: usd, counterAccountId: cash.id,
        incomingAmount: Decimal.parse('13700'), quotedRate: Decimal.parse('1385'), quotedRateUnit: CurrencyCode.usd));
    await repo.setTransferFee(t2, amount: Decimal.one, accountId: usd, day: day);
    await repo.saveTransaction(TxnDraft(day: day, kind: TransactionKind.expense, amount: Decimal.parse('10'), accountId: usd,
        quotedRate: Decimal.parse('1385'), quotedRateUnit: CurrencyCode.usd), id: t2);
    saved = (await repo.transaction(t2))!;
    expect(saved.quotedRate, isNull);
    expect(await repo.feeOf(t2), isNull);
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

  group('카드 선결제', () {
    late String bank, card, usdBank;
    setUp(() async {
      bank = await repo.saveAccount(name: '통장', kind: AccountKind.bank, currency: CurrencyCode.krw, openingBalance: Decimal.parse('100000'));
      card = await repo.saveAccount(name: '카드', kind: AccountKind.creditCard, currency: CurrencyCode.krw, openingBalance: Decimal.zero);
      usdBank = await repo.saveAccount(name: '달러', kind: AccountKind.bank, currency: CurrencyCode.usd, openingBalance: Decimal.zero);
    });

    Future<String> charge(String amount, {TransactionKind kind = TransactionKind.expense}) => repo.saveTransaction(
        TxnDraft(day: LocalDay.of(2026, 12, 1)!, kind: kind, amount: Decimal.parse(amount), accountId: card));

    test('고른 내역을 갚으면 이체가 생기고 그 내역은 안 갚은 목록에서 빠진다', () async {
      await repo.setPaymentAccount(card, bank);
      expect((await repo.watchAccounts().first).firstWhere((a) => a.id == card).paymentAccountId, bank);
      final a = await charge('10000');
      final b = await charge('5000');
      final refund = await charge('2000', kind: TransactionKind.income);
      expect((await repo.watchUnsettledCardCharges(card).first).map((t) => t.id), [a, b, refund]);

      final transfer = await repo.prepayCard(
          cardId: card, paymentAccountId: bank, day: LocalDay.of(2026, 12, 7)!, cardAmount: Decimal.parse('8000'), chargeIds: [a, refund]);
      final t = (await repo.transaction(transfer))!;
      expect(t.kind, TransactionKind.transfer);
      expect(t.accountId, bank);
      expect(t.counterAccountId, card);
      expect(t.amount, Decimal.parse('8000'));
      expect(t.incomingAmount, isNull);
      expect((await repo.watchUnsettledCardCharges(card).first).map((t) => t.id), [b]);
      expect((await repo.transaction(a))!.settledBy, transfer);
      final prepays = await repo.watchCardPrepayments(card).first;
      expect(prepays.single.$1.id, transfer);
      expect(prepays.single.$2, 2);

      // 이체를 지우면 다시 안 갚은 내역
      await repo.deleteTransactions([transfer]);
      expect((await repo.watchUnsettledCardCharges(card).first).map((t) => t.id), [a, b, refund]);
      expect(await repo.watchCardPrepayments(card).first, isEmpty);
    });

    test('금액만 갚기, 통화가 다른 결제 계좌, 잘못된 값', () async {
      final only = await repo.prepayCard(cardId: card, paymentAccountId: bank, day: LocalDay.today(), cardAmount: Decimal.parse('3000'));
      expect((await repo.watchCardPrepayments(card).first).single, isA<(Txn, int)>().having((p) => p.$2, '갚은 내역', 0));
      final fx = await repo.prepayCard(
          cardId: card, paymentAccountId: usdBank, day: LocalDay.today(), cardAmount: Decimal.parse('13000'), paidAmount: Decimal.parse('10'));
      final t = (await repo.transaction(fx))!;
      expect(t.amount, Decimal.parse('10'));
      expect(t.incomingAmount, Decimal.parse('13000'));
      expect(only, isNot(fx));
      expect(() => repo.prepayCard(cardId: card, paymentAccountId: bank, day: LocalDay.today(), cardAmount: Decimal.zero), throwsArgumentError);
      expect(() => repo.prepayCard(cardId: card, paymentAccountId: card, day: LocalDay.today(), cardAmount: Decimal.one), throwsArgumentError);
    });

    test('이미 갚은 내역·다른 계좌 내역은 다시 표시하지 않고, 결제 계좌를 지우면 비워진다', () async {
      final a = await charge('1000');
      final first = await repo.prepayCard(cardId: card, paymentAccountId: bank, day: LocalDay.today(), cardAmount: Decimal.parse('1000'), chargeIds: [a]);
      final other = await repo.saveTransaction(TxnDraft(day: LocalDay.today(), kind: TransactionKind.expense, amount: Decimal.one, accountId: bank));
      await repo.prepayCard(cardId: card, paymentAccountId: bank, day: LocalDay.today(), cardAmount: Decimal.parse('1000'), chargeIds: [a, other]);
      expect((await repo.transaction(a))!.settledBy, first);
      expect((await repo.transaction(other))!.settledBy, isNull);

      final spare = await repo.saveAccount(name: '빈 통장', kind: AccountKind.bank, currency: CurrencyCode.krw, openingBalance: Decimal.zero);
      await repo.setPaymentAccount(card, spare);
      await repo.deleteAccount(spare);
      expect((await repo.watchAccounts().first).firstWhere((x) => x.id == card).paymentAccountId, isNull);
    });

    test('기간을 주면 그날부터만, 그 앞은 수만 센다', () async {
      final old = await repo.saveTransaction(
          TxnDraft(day: LocalDay.of(2025, 1, 5)!, kind: TransactionKind.expense, amount: Decimal.one, accountId: card));
      final recent = await charge('1000');
      final from = LocalDay.of(2026, 11, 1)!.dayNumber;
      expect((await repo.watchUnsettledCardCharges(card, fromDay: from).first).map((t) => t.id), [recent]);
      expect((await repo.watchUnsettledCardCharges(card).first).map((t) => t.id), [old, recent]);
      expect(await repo.watchOlderUnsettledCount(card, from).first, 1);
    });

    test('선결제 이체나 갚은 내역을 다른 계좌로 고치면 갚음 표시를 푼다', () async {
      final a = await charge('1000');
      final b = await charge('2000');
      final c = await charge('3000');
      final pay = await repo.prepayCard(
          cardId: card, paymentAccountId: bank, day: LocalDay.today(), cardAmount: Decimal.parse('6000'), chargeIds: [a, b, c]);

      // 금액·메모만 고치면 그대로
      TxnDraft transfer(String to) => TxnDraft(
          day: LocalDay.today(), kind: TransactionKind.transfer, amount: Decimal.parse('6000'), accountId: bank, counterAccountId: to);
      await repo.saveTransaction(transfer(card), id: pay);
      expect((await repo.transaction(a))!.settledBy, pay);

      // 갚은 내역 하나를 다른 계좌로 옮기면 그 내역만 풀린다
      await repo.saveTransaction(
          TxnDraft(day: LocalDay.of(2026, 12, 1)!, kind: TransactionKind.expense, amount: Decimal.one, accountId: bank), id: c);
      expect((await repo.transaction(c))!.settledBy, isNull);
      expect((await repo.transaction(b))!.settledBy, pay);

      // 이체를 다른 계좌로 보내면 나머지도 풀린다
      await repo.saveTransaction(transfer(usdBank), id: pay);
      expect((await repo.transaction(a))!.settledBy, isNull);
      expect((await repo.transaction(b))!.settledBy, isNull);
    });
  });

  group('카드 결제일 자동 기록', () {
    late String bank, card;
    Future<String> charge(int y, int m, int d, String amount, {TransactionKind kind = TransactionKind.expense}) =>
        repo.saveTransaction(TxnDraft(day: LocalDay.of(y, m, d)!, kind: kind, amount: Decimal.parse(amount), accountId: card));

    setUp(() async {
      bank = await repo.saveAccount(name: '은행', kind: AccountKind.bank, currency: CurrencyCode.krw, openingBalance: Decimal.parse('1000000'));
      card = await repo.saveAccount(name: '카드', kind: AccountKind.creditCard, currency: CurrencyCode.krw, openingBalance: Decimal.zero);
      await repo.setPaymentAccount(card, bank);
    });

    Future<void> enable({required LocalDay since}) async {
      await repo.setCardBilling(card, payDay: 14, closeDay: 31, autoPay: true);
      await db.execute('UPDATE accounts SET auto_pay_after = ? WHERE id = ?', [since.dayNumber, card]);
    }

    test('켠 뒤 결제일마다 그 기간 사용분(지출 − 환불)을 이체로 기록하고 갚음으로 표시한다', () async {
      final old = await charge(2026, 10, 20, '50000'); // 켜기 전 기간: 건드리지 않는다
      final a = await charge(2026, 11, 3, '30000');
      final b = await charge(2026, 11, 30, '20000');
      await charge(2026, 11, 10, '5000', kind: TransactionKind.income); // 환불
      final next = await charge(2026, 12, 1, '7000'); // 다음 기간
      await enable(since: LocalDay.of(2026, 11, 20)!);

      expect(await generateCardPayments(repo, today: LocalDay.of(2026, 12, 14)!), 1);
      final pays = (await db.getAll("SELECT * FROM transactions WHERE kind = 'transfer'"));
      expect(pays, hasLength(1));
      final pay = pays.single;
      expect(pay['amount'], '45000');
      expect(pay['account_id'], bank);
      expect(pay['counter_account_id'], card);
      expect(pay['day_number'], LocalDay.of(2026, 12, 14)!.dayNumber);
      expect(pay['id'], stableId('card:$card:${LocalDay.of(2026, 12, 14)!.dayNumber}'), reason: '기기마다 같은 id');
      Future<String?> settled(String id) async => (await repo.transaction(id))!.settledBy;
      expect(await settled(a), pay['id']);
      expect(await settled(b), pay['id']);
      expect(await settled(old), isNull);
      expect(await settled(next), isNull);

      // 두 번 돌려도 같다. 지운 기록은 다시 만들지 않는다.
      expect(await generateCardPayments(repo, today: LocalDay.of(2026, 12, 20)!), 0);
      await repo.deleteTransactions([pay['id'] as String]);
      expect(await generateCardPayments(repo, today: LocalDay.of(2026, 12, 20)!), 0);
      // 다음 결제일은 기록한다.
      expect(await generateCardPayments(repo, today: LocalDay.of(2027, 1, 14)!), 1);
    });

    Future<String> transfer(int m, int d, String amount) => repo.saveTransaction(TxnDraft(
        day: LocalDay.of(2026, m, d)!, kind: TransactionKind.transfer, amount: Decimal.parse(amount), accountId: bank, counterAccountId: card));
    Future<List<String>> recorded() async => [
          for (final r in await db.getAll("SELECT amount FROM transactions WHERE recurring_key LIKE 'card:%' ORDER BY day_number"))
            r['amount'] as String,
        ];

    test('내역을 고르지 않은 선결제(은행 → 카드 이체)는 결제일 금액에서 뺀다', () async {
      final a = await charge(2026, 11, 3, '30000');
      await charge(2026, 11, 20, '20000');
      await transfer(11, 25, '15000');
      await enable(since: LocalDay.of(2026, 11, 20)!);
      expect(await generateCardPayments(repo, today: LocalDay.of(2026, 12, 14)!), 1);
      expect(await recorded(), ['35000']);
      expect((await repo.transaction(a))!.settledBy, isNotNull);
    });

    test('다 미리 갚았으면 결제일에 기록하지 않는다', () async {
      await charge(2026, 11, 3, '30000');
      await transfer(12, 14, '30000');
      await enable(since: LocalDay.of(2026, 11, 20)!);
      expect(await generateCardPayments(repo, today: LocalDay.of(2026, 12, 14)!), 0);
    });

    test('지난 대금을 늦게 적었거나 시작 잔액이 없어도 이번 대금은 줄지 않는다', () async {
      // 10월분 40,000을 결제일(11/14) 이틀 뒤에 적음 → 카드에 남은 빚으로 판단해 11월분은 그대로 나간다.
      await charge(2026, 10, 3, '40000');
      await charge(2026, 11, 3, '30000');
      await transfer(11, 16, '40000');
      await enable(since: LocalDay.of(2026, 11, 20)!);
      await generateCardPayments(repo, today: LocalDay.of(2026, 12, 14)!);
      expect(await recorded(), ['30000']);
    });

    test('시작 잔액 없이 옛 대금을 갚은 이체는 다음 대금을 줄이지 않는다', () async {
      await transfer(11, 14, '500000');
      await charge(2026, 11, 3, '30000');
      await enable(since: LocalDay.of(2026, 11, 20)!);
      await generateCardPayments(repo, today: LocalDay.of(2026, 12, 14)!);
      expect(await recorded(), ['30000']);
    });

    test('켠 날 이전 결제일, 결제 계좌 통화가 다른 카드는 기록하지 않는다', () async {
      await charge(2026, 11, 3, '30000');
      await enable(since: LocalDay.of(2026, 12, 14)!);
      expect(await generateCardPayments(repo, today: LocalDay.of(2026, 12, 14)!), 0, reason: '켠 날 결제일은 이미 손으로 적었을 수 있다');

      await charge(2026, 12, 3, '10000');
      final usd = await repo.saveAccount(name: '달러', kind: AccountKind.bank, currency: CurrencyCode.usd, openingBalance: Decimal.zero);
      await repo.setPaymentAccount(card, usd);
      expect(await generateCardPayments(repo, today: LocalDay.of(2027, 1, 14)!), 0);
    });

    test('자동 기록을 끄면 기준일이 지워지고, 다시 켜면 그날부터', () async {
      await repo.setCardBilling(card, payDay: 14, closeDay: 31, autoPay: true);
      final row = await db.get('SELECT * FROM accounts WHERE id = ?', [card]);
      expect(row['auto_pay_after'], LocalDay.today().dayNumber);
      expect(row['pay_day'], 14);
      await repo.setCardBilling(card, payDay: 14, closeDay: 31, autoPay: false);
      expect((await db.get('SELECT auto_pay_after FROM accounts WHERE id = ?', [card]))['auto_pay_after'], isNull);
    });

    group('예상 금액으로 자동 기록한 뒤 청구 금액을 확정하면', () {
      final day = LocalDay.of(2026, 11, 3)!;
      TxnDraft dollars(String amount, {bool pending = true}) => TxnDraft(
          day: day, kind: TransactionKind.expense, amount: Decimal.parse(amount), accountId: card,
          original: Money(Decimal.fromInt(50), CurrencyCode.usd), billingPending: pending);
      late String foreign;
      setUp(() async {
        foreign = await repo.saveTransaction(dollars('66738'));
        await charge(2026, 11, 4, '10000');
        await enable(since: LocalDay.of(2026, 11, 20)!);
        await generateCardPayments(repo, today: LocalDay.of(2026, 12, 14)!);
        expect(await recorded(), ['76738']);
      });

      test('이체도 차액만큼 맞는다(한 번만)', () async {
        await repo.confirmBilling(foreign, Decimal.parse('70430'));
        expect(await recorded(), ['80430']);
        await repo.confirmBilling(foreign, Decimal.parse('70430'));
        expect(await recorded(), ['80430']);
      });

      test('거래를 고쳐서 확정해도 맞는다', () async {
        await repo.saveTransaction(dollars('60000', pending: false), id: foreign);
        expect(await recorded(), ['70000']);
      });

      test('이미 실제 대금으로 고친 이체는 건드리지 않는다', () async {
        await db.execute("UPDATE transactions SET amount = '80430' WHERE recurring_key LIKE 'card:%'");
        await repo.confirmBilling(foreign, Decimal.parse('70430'));
        expect(await recorded(), ['80430']);
      });

      test('합계보다 작게 고친 이체도 건드리지 않는다(여러 건을 차례로 확정해도)', () async {
        await db.execute("UPDATE transactions SET amount = '76000' WHERE recurring_key LIKE 'card:%'");
        await repo.confirmBilling(foreign, Decimal.parse('66000'));
        expect(await recorded(), ['76000']);
      });

      test('손으로 갚은 선결제는 건드리지 않는다', () async {
        final id = await repo.saveTransaction(dollars('66738'));
        final pay = await repo.prepayCard(
            cardId: card, paymentAccountId: bank, day: day, cardAmount: Decimal.parse('66738'), chargeIds: [id]);
        await repo.confirmBilling(id, Decimal.parse('70430'));
        expect((await repo.transaction(pay))!.amount, Decimal.parse('66738'));
      });
    });

    test('금액만 선결제한 카드: 합계보다 작은 자동 이체도 청구 금액을 확정하면 맞고, 늦게 적은 내역은 섞이지 않는다', () async {
      TxnDraft dollars(String amount) => TxnDraft(
          day: LocalDay.of(2026, 11, 3)!, kind: TransactionKind.expense, amount: Decimal.parse(amount), accountId: card,
          original: Money(Decimal.fromInt(50), CurrencyCode.usd), billingPending: true);
      final foreign = await repo.saveTransaction(dollars('60000'));
      await charge(2026, 11, 4, '10000');
      await enable(since: LocalDay.of(2026, 11, 20)!);
      await repo.saveTransaction(TxnDraft(
          day: LocalDay.of(2026, 11, 25)!, kind: TransactionKind.transfer, amount: Decimal.parse('30000'), accountId: bank, counterAccountId: card));
      await generateCardPayments(repo, today: LocalDay.of(2026, 12, 14)!);
      expect(await recorded(), ['40000']);
      await charge(2026, 11, 5, '5000'); // 자동 기록 뒤에 늦게 적은 내역
      await repo.confirmBilling(foreign, Decimal.parse('63000'));
      expect(await recorded(), ['43000']);
    });
  });
}
