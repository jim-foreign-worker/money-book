import 'dart:convert';
import 'dart:io';

import 'package:decimal/decimal.dart';
import 'package:path/path.dart' as p;
import 'package:powersync/powersync.dart';
import 'package:powersync/sqlite_async.dart' show SqliteWriteContext;
import 'package:uuid/uuid.dart';

import '../core/currency_code.dart';
import '../core/decimal_text.dart';
import '../core/local_day.dart';
import '../core/money.dart';
import '../core/records.dart';
import 'card_bills.dart' show amountDue;
import 'models.dart';
import 'schema.dart';

const _uuid = Uuid();
String newId() => _uuid.v4();

/// 같은 [key] 면 어느 기기에서나 같은 id. 두 기기가 동기화 전에 같은 자동 기록을 만들어도 한 행이 된다.
String stableId(String key) => _uuid.v5(Namespace.url.value, 'https://moneybookplus.com/id/$key');
String _now() => DateTime.now().toUtc().toIso8601String();
int _b(bool v) => v ? 1 : 0;

/// 로그인 전 기기 안에서 쓰는 사용자 id. 로그인하면 [LedgerRepository.claimLocalRows] 가 실제 user id 로 바꾼다.
const localUserId = 'local';

/// 거래 저장 값(새로 만들기·고치기 공통).
class TxnDraft {
  TxnDraft({
    required this.day,
    required this.kind,
    required this.amount,
    required this.accountId,
    this.counterAccountId,
    this.incomingAmount,
    this.categoryId,
    this.content = '',
    this.memo = '',
    this.tags = const [],
    this.sourceMessage = '',
    this.recurringKey,
    this.importBatchId,
    this.quotedRate,
    this.quotedRateUnit,
    this.refundPending = false,
    this.original,
    this.billingPending = false,
  });

  LocalDay day;
  TransactionKind kind;
  Decimal amount;
  String accountId;
  String? counterAccountId;
  Decimal? incomingAmount;
  String? categoryId;
  String content;
  String memo;
  List<String> tags;
  String sourceMessage;
  String? recurringKey;
  String? importBatchId;

  /// 은행 고시 환율(이체 전용, 기록용): 1 [quotedRateUnit] = [quotedRate] (상대 통화).
  Decimal? quotedRate;
  CurrencyCode? quotedRateUnit;

  /// 환급 예정(지출에서만 저장된다).
  bool refundPending;

  /// 해외 결제: 실제로 결제한 외화 금액(이체에는 저장하지 않는다). [amount] 는 계좌 통화 금액.
  Money? original;

  /// [amount] 가 카드사 청구 전 예상 금액인가([original] 이 있을 때만 저장된다).
  bool billingPending;
}

/// 가계부 데이터 읽기·쓰기. 화면은 watch* 스트림을 구독한다.
class LedgerRepository {
  LedgerRepository(this.db, this.householdId, {this.userId = localUserId});

  final PowerSyncDatabase db;
  final String householdId;

  /// 새로 만드는 계좌·거래의 주인·작성자. 로그인 전에는 [localUserId].
  final String userId;

  // ───────── 첫 실행 ─────────

  /// 가계부가 없으면 만든다(기본 통화, 현금 계좌, 기본 분류). 가계부 id 를 돌려준다.
  /// 이름은 [name] 으로 첫 실행 때의 기기 언어로 만든다(이후로는 사용자가 고치는 자료).
  static Future<String> ensureDefaults(PowerSyncDatabase db,
      {required CurrencyCode baseCurrency, String Function(String ko) name = _same, String owner = localUserId}) async {
    final existing = await db.getOptional('SELECT id FROM households ORDER BY created_at LIMIT 1');
    if (existing != null) return existing['id'] as String;
    final id = newId();
    final now = _now();
    await db.writeTransaction((tx) async {
      await tx.execute(
        'INSERT INTO households (id, name, base_currency, owner_id, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?)',
        [id, name('내 가계부'), baseCurrency.code, owner, now, now],
      );
      await tx.execute(
        'INSERT INTO accounts (id, household_id, name, kind, currency, opening_balance, visibility, owner_id, is_hidden, sort_order, created_at, updated_at) '
        "VALUES (?, ?, ?, 'cash', ?, '0', 'shared', ?, 0, 0, ?, ?)",
        [newId(), id, name('현금'), baseCurrency.code, owner, now, now],
      );
      for (final (kind, names) in [(TransactionKind.expense, defaultExpenseCategories), (TransactionKind.income, defaultIncomeCategories)]) {
        for (var i = 0; i < names.length; i++) {
          await tx.execute(
            'INSERT INTO categories (id, household_id, parent_id, name, kind, sort_order, updated_at) VALUES (?, ?, NULL, ?, ?, ?, ?)',
            [newId(), id, name(names[i]), kind.name, i, now],
          );
        }
      }
    });
    return id;
  }

  static String _same(String ko) => ko;

  /// 로그인 전에 만든 행의 주인·작성자를 로그인한 사용자로 바꾼다(계정에 올리기 전).
  static Future<void> claimLocalRows(PowerSyncDatabase db, String userId) => db.writeTransaction((tx) async {
        await tx.execute('UPDATE households SET owner_id = ? WHERE owner_id = ?', [userId, localUserId]);
        await tx.execute('UPDATE accounts SET owner_id = ? WHERE owner_id = ?', [userId, localUserId]);
        await tx.execute('UPDATE transactions SET created_by = ? WHERE created_by = ?', [userId, localUserId]);
        await tx.execute('UPDATE import_batches SET created_by = ? WHERE created_by = ?', [userId, localUserId]);
      });

  /// 로그인 전에 쓴 기록이 있는가(기본 계좌·분류만 있으면 없음).
  static Future<bool> hasUserData(PowerSyncDatabase db) async {
    final r = await db.get('SELECT (SELECT COUNT(*) FROM transactions) AS t, (SELECT COUNT(*) FROM accounts) AS a, '
        '(SELECT COUNT(*) FROM recurring_rules) AS r, (SELECT COUNT(*) FROM budgets) AS b');
    return (r['t'] as int) > 0 || (r['a'] as int) > 1 || (r['r'] as int) > 0 || (r['b'] as int) > 0;
  }

  /// 이 기기에 있는 가계부 목록(로그인하면 내가 속한 가계부가 모두 내려온다).
  Stream<List<Household>> watchHouseholds() =>
      db.watch('SELECT * FROM households ORDER BY created_at').map((rs) => rs.map(Household.new).toList());

  /// 이 가계부에서 내 역할(owner · admin · member · child). 로그인 전에는 null.
  Stream<String?> watchMyRole() => db
      .watch('SELECT role FROM household_members WHERE household_id = ? AND user_id = ?', parameters: [householdId, userId])
      .map((rs) => rs.isEmpty ? null : rs.first['role'] as String?);

  /// 첫 실행 때 만드는 분류. 이후에는 사용자가 분류 관리에서 자유롭게 고친다.
  static const defaultExpenseCategories = [
    '식비', '교통/차량', '문화생활', '간식비', '패션/미용', '생활용품', '주거/통신', '건강', '교육', '경조사/회비',
    '부모님', '기타', '공과금', '회사환급', '세금', '기부금', '회사 관련', '친목', '선물',
  ];
  static const defaultIncomeCategories = ['월급', '부수입', '용돈', '상여', '금융소득', '기타', '환급금', '축의금'];

  // ───────── 가계부 ─────────

  Stream<Household> watchHousehold() =>
      db.watch('SELECT * FROM households WHERE id = ?', parameters: [householdId]).map((rs) => Household(rs.first));

  Future<void> setBaseCurrency(CurrencyCode currency) => db.execute(
      'UPDATE households SET base_currency = ?, updated_at = ? WHERE id = ?', [currency.code, _now(), householdId]);

  // ───────── 계좌 ─────────

  Stream<List<Account>> watchAccounts() => db
      .watch('SELECT * FROM accounts WHERE household_id = ? ORDER BY sort_order, created_at', parameters: [householdId])
      .map((rs) => rs.map(Account.new).toList());

  Stream<List<AccountGroup>> watchGroups() => db
      .watch('SELECT * FROM account_groups WHERE household_id = ? ORDER BY sort_order, name', parameters: [householdId])
      .map((rs) => rs.map(AccountGroup.new).toList());

  Future<String> saveAccount({
    String? id,
    required String name,
    required AccountKind kind,
    required CurrencyCode currency,
    required Decimal openingBalance,
    String? groupId,
    bool isPrivate = false,
    bool isHidden = false,
    int? sortOrder,
  }) async {
    final now = _now();
    if (id == null) {
      final newAccount = newId();
      final order = sortOrder ??
          ((await db.get('SELECT COALESCE(MAX(sort_order), -1) + 1 AS n FROM accounts WHERE household_id = ?', [householdId]))['n'] as int);
      await db.execute(
        'INSERT INTO accounts (id, household_id, group_id, name, kind, currency, opening_balance, visibility, owner_id, is_hidden, sort_order, created_at, updated_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [newAccount, householdId, groupId, name, kind.name, currency.code, DecimalText.encode(openingBalance),
          isPrivate ? 'private' : 'shared', userId, _b(isHidden), order, now, now],
      );
      return newAccount;
    }
    await db.execute(
      'UPDATE accounts SET group_id = ?, name = ?, kind = ?, currency = ?, opening_balance = ?, visibility = ?, is_hidden = ?, '
      'sort_order = COALESCE(?, sort_order), updated_at = ? WHERE id = ?',
      [groupId, name, kind.name, currency.code, DecimalText.encode(openingBalance), isPrivate ? 'private' : 'shared',
        _b(isHidden), sortOrder, now, id],
    );
    return id;
  }

  Future<bool> accountHasTransactions(String id) async =>
      (await db.getOptional('SELECT 1 FROM transactions WHERE account_id = ? OR counter_account_id = ? LIMIT 1', [id, id])) != null;

  /// 거래가 있는 계좌는 지우지 않는다(숨기기로 대신).
  Future<void> deleteAccount(String id) async {
    if (await accountHasTransactions(id)) throw StateError('account has transactions');
    await db.writeTransaction((tx) async {
      await tx.execute('DELETE FROM recurring_rules WHERE account_id = ?', [id]);
      await tx.execute('UPDATE accounts SET payment_account_id = NULL, updated_at = ? WHERE payment_account_id = ?', [_now(), id]);
      await tx.execute('DELETE FROM accounts WHERE id = ?', [id]);
    });
  }

  Future<void> reorderAccounts(List<String> ids) => db.writeTransaction((tx) async {
        for (var i = 0; i < ids.length; i++) {
          await tx.execute('UPDATE accounts SET sort_order = ?, updated_at = ? WHERE id = ?', [i, _now(), ids[i]]);
        }
      });

  Future<String> saveGroup({String? id, required String name}) async {
    if (id == null) {
      final g = newId();
      final order = (await db.get('SELECT COALESCE(MAX(sort_order), -1) + 1 AS n FROM account_groups WHERE household_id = ?', [householdId]))['n'];
      await db.execute('INSERT INTO account_groups (id, household_id, name, sort_order, updated_at) VALUES (?, ?, ?, ?, ?)',
          [g, householdId, name, order, _now()]);
      return g;
    }
    await db.execute('UPDATE account_groups SET name = ?, updated_at = ? WHERE id = ?', [name, _now(), id]);
    return id;
  }

  Future<void> deleteGroup(String id) => db.writeTransaction((tx) async {
        await tx.execute('UPDATE accounts SET group_id = NULL WHERE group_id = ?', [id]);
        await tx.execute('DELETE FROM account_groups WHERE id = ?', [id]);
      });

  // ───────── 분류 ─────────

  Stream<List<Category>> watchCategories() => db
      .watch('SELECT * FROM categories WHERE household_id = ? ORDER BY sort_order, name', parameters: [householdId])
      .map((rs) => rs.map(Category.new).toList());

  Future<String> saveCategory({String? id, required String name, required TransactionKind kind, String? parentId}) async {
    if (id == null) {
      final c = newId();
      final order = (await db.get(
          'SELECT COALESCE(MAX(sort_order), -1) + 1 AS n FROM categories WHERE household_id = ? AND kind = ? AND parent_id IS ?',
          [householdId, kind.name, parentId]))['n'];
      await db.execute(
          'INSERT INTO categories (id, household_id, parent_id, name, kind, sort_order, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?)',
          [c, householdId, parentId, name, kind.name, order, _now()]);
      return c;
    }
    await db.execute('UPDATE categories SET name = ?, updated_at = ? WHERE id = ?', [name, _now(), id]);
    return id;
  }

  /// 분류를 지우면 소분류·예산도 지우고, 그 분류의 거래·고정 지출은 '미분류'가 된다.
  Future<void> deleteCategory(String id) => db.writeTransaction((tx) async {
        final ids = [id, ...(await tx.getAll('SELECT id FROM categories WHERE parent_id = ?', [id])).map((r) => r['id'] as String)];
        for (final c in ids) {
          await tx.execute('UPDATE transactions SET category_id = NULL WHERE category_id = ?', [c]);
          await tx.execute('UPDATE recurring_rules SET category_id = NULL WHERE category_id = ?', [c]);
          await tx.execute('DELETE FROM budgets WHERE category_id = ?', [c]);
          await tx.execute('DELETE FROM categories WHERE id = ?', [c]);
        }
      });

  Future<void> reorderCategories(List<String> ids) => db.writeTransaction((tx) async {
        for (var i = 0; i < ids.length; i++) {
          await tx.execute('UPDATE categories SET sort_order = ?, updated_at = ? WHERE id = ?', [i, _now(), ids[i]]);
        }
      });

  // ───────── 거래 ─────────

  static const _txnSelect = 'SELECT t.*, (SELECT COUNT(*) FROM attachments a WHERE a.transaction_id = t.id) AS attachment_count '
      'FROM transactions t ';

  /// 기간 안 거래(최근 날짜·최근 입력 순).
  Stream<List<Txn>> watchTransactions(LocalDay from, LocalDay to) => db
      .watch('$_txnSelect WHERE t.household_id = ? AND t.day_number BETWEEN ? AND ? ORDER BY t.day_number DESC, t.created_at DESC',
          parameters: [householdId, from.dayNumber, to.dayNumber])
      .map((rs) => rs.map(Txn.new).toList());

  /// 전체 거래(잔액·통계·내보내기).
  Stream<List<Txn>> watchAllTransactions() => db
      .watch('$_txnSelect WHERE t.household_id = ? ORDER BY t.day_number DESC, t.created_at DESC', parameters: [householdId])
      .map((rs) => rs.map(Txn.new).toList());

  Future<List<Txn>> transactionsBetween(int lowDay, int highDay) async =>
      (await db.getAll('$_txnSelect WHERE t.household_id = ? AND t.day_number BETWEEN ? AND ?', [householdId, lowDay, highDay]))
          .map(Txn.new)
          .toList();

  Future<Txn?> transaction(String id) async {
    final r = await db.getOptional('$_txnSelect WHERE t.id = ?', [id]);
    return r == null ? null : Txn(r);
  }

  Stream<List<Txn>> watchPendingCancellations() => db
      .watch("$_txnSelect WHERE t.household_id = ? AND t.pending_cancel_message != '' ORDER BY t.day_number DESC",
          parameters: [householdId])
      .map((rs) => rs.map(Txn.new).toList());

  /// 환급 예정 지출(오래된 것부터: 오래 안 들어온 환급을 먼저 보게).
  Stream<List<Txn>> watchRefundPending() => db
      .watch("$_txnSelect WHERE t.household_id = ? AND t.kind = 'expense' AND t.refund_pending = 1 ORDER BY t.day_number, t.created_at",
          parameters: [householdId])
      .map((rs) => rs.map(Txn.new).toList());

  /// 카드사 청구 금액이 아직 안 나온 해외 결제(오래된 것부터).
  Stream<List<Txn>> watchBillingPending() => db
      .watch("$_txnSelect WHERE t.household_id = ? AND t.kind <> 'transfer' AND t.billing_pending = 1 AND t.original_amount IS NOT NULL "
          'ORDER BY t.day_number, t.created_at',
          parameters: [householdId])
      .map((rs) => rs.map(Txn.new).toList());

  /// 해외 결제의 청구 금액(계좌 통화)을 확정한다. 외화 금액은 기록으로 남는다.
  Future<void> confirmBilling(String id, Decimal amount) => db.writeTransaction((tx) async {
        await _adjustAutoPayment(tx, id, amount);
        await tx.execute('UPDATE transactions SET amount = ?, billing_pending = 0, updated_at = ? WHERE id = ?',
            [DecimalText.encode(amount), _now(), id]);
      });

  /// 예상 금액으로 카드 대금이 이미 자동 기록된 해외 결제의 금액을 [amount] 로 바꾸기 직전에, 그 자동 이체도 맞춘다.
  /// 손으로 갚은 선결제와, 사용자가 실제 대금으로 고친 이체는 건드리지 않는다. 고치지 않은 이체인지는 금액으로 안다:
  /// 갚은 내역의 합계와 같거나, 선결제를 뺀 대금([amountDue])과 같으면 자동으로 적은 그대로다.
  Future<void> _adjustAutoPayment(SqliteWriteContext tx, String id, Decimal amount) async {
    final row = await tx.getOptional('SELECT * FROM transactions WHERE id = ?', [id]);
    if (row == null) return;
    final charge = Txn(row);
    if (!charge.billingPending || charge.settledBy == null || charge.amount == amount) return;
    final payRow = await tx.getOptional(
        "SELECT * FROM transactions WHERE id = ? AND kind = 'transfer' AND recurring_key LIKE 'card:%' AND account_id IN ($_editableAccounts)",
        [charge.settledBy, householdId, userId]);
    if (payRow == null) return;
    final pay = Txn(payRow);
    Decimal signed(Txn t, Decimal value) => t.kind == TransactionKind.income ? -value : value;
    final before = (await tx.getAll('SELECT * FROM transactions WHERE settled_by = ?', [pay.id]))
        .map(Txn.new)
        .fold(Decimal.zero, (sum, t) => sum + signed(t, t.amount));
    final delta = signed(charge, amount - charge.amount);
    final Decimal next;
    if (pay.amount == before) {
      next = before + delta;
    } else {
      final cardId = pay.counterAccountId;
      final cardRow = await tx.getOptional('SELECT * FROM accounts WHERE id = ?', [cardId]);
      final card = cardRow == null ? null : Account(cardRow);
      // 자동 기록의 키는 'card:<카드>:<결제일>' 이다(이체 날짜는 사용자가 고칠 수 있다). 결제일 설정이 바뀌었으면 알 수 없다.
      final payDay = int.tryParse((pay.recurringKey ?? '').split(':').last);
      final statement = payDay == null
          ? null
          : card?.billing?.statementsDue(after: LocalDay.fromDayNumber(payDay - 1), through: LocalDay.fromDayNumber(payDay)).firstOrNull;
      if (card == null || statement == null) return;
      Future<Decimal> due() async => amountDue(
          card, statement, (await tx.getAll('SELECT * FROM transactions WHERE account_id = ? OR counter_account_id = ?', [cardId, cardId])).map(Txn.new),
          redoing: pay.id);
      if (pay.amount != await due()) return;
      // 새 금액으로 다시 계산한다(부르는 쪽이 곧바로 같은 금액을 저장한다).
      await tx.execute('UPDATE transactions SET amount = ? WHERE id = ?', [DecimalText.encode(amount), id]);
      next = await due();
    }
    if (next <= Decimal.zero) return;
    await tx.execute('UPDATE transactions SET amount = ?, updated_at = ? WHERE id = ?', [DecimalText.encode(next), _now(), pay.id]);
  }

  /// 환급 예정 표시를 켜거나 끈다(지출에만).
  Future<void> setRefundPending(String id, bool pending) => db.execute(
      "UPDATE transactions SET refund_pending = ?, updated_at = ? WHERE id = ? AND (kind = 'expense' OR ? = 0)",
      [_b(pending), _now(), id, _b(pending)]);

  Stream<List<Txn>> watchMessageTransactions() => db
      .watch("$_txnSelect WHERE t.household_id = ? AND t.source_message != '' ORDER BY t.day_number DESC, t.created_at DESC",
          parameters: [householdId])
      .map((rs) => rs.map(Txn.new).toList());

  Future<String> saveTransaction(TxnDraft d, {String? id, String? insertId, SqliteWriteContext? tx}) async {
    final now = _now();
    final kind = d.kind;
    final counter = kind == TransactionKind.transfer ? d.counterAccountId : null;
    final incoming = kind == TransactionKind.transfer && d.incomingAmount != null ? DecimalText.encode(d.incomingAmount!) : null;
    final category = kind == TransactionKind.transfer ? null : d.categoryId;
    final hasRate = kind == TransactionKind.transfer && d.quotedRate != null && d.quotedRateUnit != null;
    final rate = hasRate ? DecimalText.encode(d.quotedRate!) : null;
    final rateUnit = hasRate ? d.quotedRateUnit!.code : null;
    final refund = _b(kind == TransactionKind.expense && d.refundPending);
    final original = kind == TransactionKind.transfer ? null : d.original;
    final originalAmount = original == null ? null : DecimalText.encode(original.amount);
    final billing = _b(original != null && d.billingPending);
    final exec = tx?.execute ?? db.execute;
    if (id == null) {
      final t = insertId ?? newId();
      await exec(
        'INSERT INTO transactions (id, household_id, account_id, counter_account_id, category_id, import_batch_id, day_number, kind, amount, '
        "incoming_amount, content, memo, tags, recurring_key, source_message, pending_cancel_message, quoted_rate, quoted_rate_unit, "
        'refund_pending, original_amount, original_currency, billing_pending, created_by, created_at, updated_at) '
        "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, '', ?, ?, ?, ?, ?, ?, ?, ?, ?)",
        [t, householdId, d.accountId, counter, category, d.importBatchId, d.day.dayNumber, kind.name, DecimalText.encode(d.amount),
          incoming, d.content, d.memo, d.tags.join(','), d.recurringKey, d.sourceMessage, rate, rateUnit, refund,
          originalAmount, original?.currency.code, billing, userId, now, now],
      );
      return t;
    }
    Future<void> update(SqliteWriteContext c) async {
      final old = await c.getOptional('SELECT account_id, kind FROM transactions WHERE id = ?', [id]);
      if (old?['account_id'] == d.accountId && old?['kind'] == kind.name) await _adjustAutoPayment(c, id, d.amount);
      await c.execute(
        'UPDATE transactions SET account_id = ?, counter_account_id = ?, category_id = ?, day_number = ?, kind = ?, amount = ?, '
        'incoming_amount = ?, content = ?, memo = ?, tags = ?, quoted_rate = ?, quoted_rate_unit = ?, refund_pending = ?, '
        'original_amount = ?, original_currency = ?, billing_pending = ?, updated_at = ? WHERE id = ?',
        [d.accountId, counter, category, d.day.dayNumber, kind.name, DecimalText.encode(d.amount), incoming, d.content, d.memo,
          d.tags.join(','), rate, rateUnit, refund, originalAmount, original?.currency.code, billing, now, id],
      );
    }

    await (tx != null ? update(tx) : db.writeTransaction(update));
    // 이체가 아니게 되면 딸린 수수료도 지운다(서버는 이체를 지울 때만 함께 지운다).
    if (kind != TransactionKind.transfer) {
      for (final fee in await (tx?.getAll ?? db.getAll)('SELECT id FROM transactions WHERE fee_for = ?', [id])) {
        await exec('DELETE FROM attachments WHERE transaction_id = ?', [fee['id']]);
        await exec('DELETE FROM transactions WHERE id = ?', [fee['id']]);
      }
    }
    // 선결제 연결이 더는 맞지 않으면 푼다: 이 거래가 선결제 이체였는데 그 카드로 가는 이체가 아니게 됐거나,
    // 갚음 표시된 카드 내역이었는데 다른 계좌·종류로 바뀐 경우. 안 그러면 되돌릴 곳 없이 "갚음"으로 남는다.
    await exec(
      "UPDATE transactions SET settled_by = NULL, updated_at = ? WHERE settled_by = ? AND (? <> 'transfer' OR account_id <> COALESCE(?, ''))",
      [now, id, kind.name, counter],
    );
    await exec(
      "UPDATE transactions SET settled_by = NULL, updated_at = ? WHERE id = ? AND settled_by IS NOT NULL AND (kind NOT IN ('expense', 'income') "
      "OR account_id <> COALESCE((SELECT p.counter_account_id FROM transactions p WHERE p.id = transactions.settled_by AND p.kind = 'transfer'), ''))",
      [now, id],
    );
    return id;
  }

  /// 이체에 딸린 수수료 지출(없으면 null).
  Future<Txn?> feeOf(String transferId) async {
    final r = await db.getOptional('$_txnSelect WHERE t.fee_for = ? ORDER BY t.created_at LIMIT 1', [transferId]);
    return r == null ? null : Txn(r);
  }

  /// 이체의 수수료를 정한다. [amount] 가 없거나 0이면 지운다. 수수료는 [accountId] 에서 빠진 지출로 남아
  /// 잔액·통계에 그대로 잡히고, 이체 날짜를 따른다.
  Future<void> setTransferFee(String transferId,
      {required Decimal? amount, required String accountId, required LocalDay day, String? categoryId, String content = ''}) async {
    final existing = await db.getAll('SELECT id FROM transactions WHERE fee_for = ? ORDER BY created_at', [transferId]);
    final keep = amount != null && amount > Decimal.zero ? (existing.firstOrNull?['id'] as String?) : null;
    final drop = [for (final r in existing) if (r['id'] != keep) (r['id'] as String)];
    if (drop.isNotEmpty) await deleteTransactions(drop);
    if (amount == null || amount <= Decimal.zero) return;
    final now = _now();
    if (keep != null) {
      await db.execute('UPDATE transactions SET account_id = ?, amount = ?, day_number = ?, category_id = ?, content = ?, updated_at = ? '
          'WHERE id = ?', [accountId, DecimalText.encode(amount), day.dayNumber, categoryId, content, now, keep]);
      return;
    }
    await db.execute(
      'INSERT INTO transactions (id, household_id, account_id, category_id, day_number, kind, amount, content, memo, tags, '
      "source_message, pending_cancel_message, fee_for, created_by, created_at, updated_at) VALUES (?, ?, ?, ?, ?, 'expense', ?, ?, '', '', '', '', ?, ?, ?, ?)",
      [newId(), householdId, accountId, categoryId, day.dayNumber, DecimalText.encode(amount), content, transferId, userId, now, now],
    );
  }

  /// 거래와 첨부 사진(기록과 이 기기의 사진 파일)을 함께 지운다. 이체에 딸린 수수료도 함께 지운다.
  Future<void> deleteTransactions(Iterable<String> ids) async {
    final files = <String>[];
    final all = {...ids};
    for (final id in ids) {
      for (final fee in await db.getAll('SELECT id FROM transactions WHERE fee_for = ?', [id])) {
        all.add(fee['id'] as String);
      }
    }
    await db.writeTransaction((tx) async {
      for (final id in all) {
        files.addAll(await _deleteAttachmentsOf(tx, id));
        await _unsettleBy(tx, id);
        await tx.execute('DELETE FROM transactions WHERE id = ?', [id]);
      }
    });
    await _deleteLocalFiles(files);
  }

  /// 거래 하나의 첨부 기록을 지우고, 지울 이 기기의 사진 파일 경로를 돌려준다(파일은 커밋 뒤에 지운다).
  Future<List<String>> _deleteAttachmentsOf(SqliteWriteContext tx, String transactionId) async {
    final rows = await tx.getAll(
        'SELECT f.id, f.image_path, f.thumb_path FROM attachment_files f JOIN attachments a ON a.id = f.id WHERE a.transaction_id = ?',
        [transactionId]);
    for (final r in rows) {
      await tx.execute('DELETE FROM attachment_files WHERE id = ?', [r['id']]);
    }
    await tx.execute('DELETE FROM attachments WHERE transaction_id = ?', [transactionId]);
    return [
      for (final r in rows) ...[r['image_path'] as String?, r['thumb_path'] as String?].nonNulls,
    ];
  }

  static Future<void> _deleteLocalFiles(List<String> paths) async {
    for (final path in paths) {
      try {
        await File(path).delete();
      } catch (_) {}
    }
  }

  /// 선결제 이체를 지우면 그 이체로 갚았다고 표시한 내역을 다시 "안 갚음"으로 돌린다(서버는 FK 가 같은 일을 한다).
  Future<void> _unsettleBy(SqliteWriteContext tx, String transactionId) => tx.execute(
      'UPDATE transactions SET settled_by = NULL, updated_at = ? WHERE settled_by = ?', [_now(), transactionId]);

  // ───────── 카드 선결제 ─────────

  /// 카드 결제일·마감일과 결제일 자동 기록. 자동 기록을 새로 켜면 오늘 뒤의 결제일부터 기록한다
  /// (이미 손으로 적어 온 지난 대금과 겹치지 않게). 이미 켜져 있으면 어디까지 기록했는지 그대로 둔다.
  Future<void> setCardBilling(String cardId, {int? payDay, int? closeDay, required bool autoPay}) async {
    final row = await db.getOptional('SELECT auto_pay_after FROM accounts WHERE id = ?', [cardId]);
    final current = row?['auto_pay_after'] as int?;
    final after = !autoPay || payDay == null || closeDay == null ? null : current ?? LocalDay.today().dayNumber;
    await db.execute('UPDATE accounts SET pay_day = ?, close_day = ?, auto_pay_after = ?, updated_at = ? WHERE id = ?',
        [payDay, closeDay, after, _now(), cardId]);
  }

  /// 카드의 결제 계좌를 정한다(없애려면 null).
  Future<void> setPaymentAccount(String cardId, String? paymentAccountId) => db.execute(
      'UPDATE accounts SET payment_account_id = ?, updated_at = ? WHERE id = ?',
      [paymentAccountId == cardId ? null : paymentAccountId, _now(), cardId]);

  /// 카드에서 아직 갚지 않은 사용 내역(지출, 그리고 환불·캐시백 같은 수입). 오래된 것부터.
  /// [fromDay] 를 주면 그날부터(평소 결제일에 나간 지난 내역까지 다 보이지 않게).
  Stream<List<Txn>> watchUnsettledCardCharges(String cardId, {int? fromDay}) => db
      .watch("$_txnSelect WHERE t.account_id = ? AND t.kind IN ('expense', 'income') AND t.settled_by IS NULL "
          'AND t.day_number >= ? ORDER BY t.day_number, t.created_at', parameters: [cardId, fromDay ?? -1 << 31])
      .map((rs) => rs.map(Txn.new).toList());

  /// [fromDay] 앞에 남은, 아직 갚지 않은 카드 사용 내역 수.
  Stream<int> watchOlderUnsettledCount(String cardId, int fromDay) => db
      .watch("SELECT COUNT(*) AS n FROM transactions WHERE account_id = ? AND kind IN ('expense', 'income') "
          'AND settled_by IS NULL AND day_number < ?', parameters: [cardId, fromDay])
      .map((rs) => rs.first['n'] as int);

  /// 카드로 들어온 최근 결제(이체) 20건과 각 이체로 갚았다고 표시한 내역 수.
  Stream<List<(Txn, int)>> watchCardPrepayments(String cardId) => db
      .watch("$_txnSelect WHERE t.counter_account_id = ? AND t.kind = 'transfer' ORDER BY t.day_number DESC, t.created_at DESC LIMIT 20",
          parameters: [cardId])
      .asyncMap((rs) async => [
            for (final r in rs)
              (Txn(r), (await db.get('SELECT COUNT(*) AS n FROM transactions WHERE settled_by = ?', [r['id']]))['n'] as int),
          ]);

  /// 카드 선결제: 결제 계좌 → 카드 이체를 만들고 고른 내역을 "갚음"으로 표시한다(한 번에).
  /// [cardAmount] 는 카드 통화 금액, [paidAmount] 는 결제 계좌 통화가 다를 때 결제 계좌에서 빠진 금액.
  /// 내역을 고르지 않고 금액만 갚아도 된다. 실제 돈을 옮기지 않는 기록이다.
  Future<String> prepayCard({
    required String cardId,
    required String paymentAccountId,
    required LocalDay day,
    required Decimal cardAmount,
    Decimal? paidAmount,
    Iterable<String> chargeIds = const [],
    String content = '',
    String memo = '',
  }) async {
    if (cardAmount <= Decimal.zero) throw ArgumentError('amount must be positive');
    if (paymentAccountId == cardId) throw ArgumentError('payment account is the card');
    final sameCurrency = paidAmount == null;
    return db.writeTransaction((tx) async {
      final transfer = await saveTransaction(
        TxnDraft(
          day: day,
          kind: TransactionKind.transfer,
          amount: sameCurrency ? cardAmount : paidAmount,
          incomingAmount: sameCurrency ? null : cardAmount,
          accountId: paymentAccountId,
          counterAccountId: cardId,
          content: content,
          memo: memo,
        ),
        tx: tx,
      );
      for (final c in chargeIds) {
        await tx.execute(
            "UPDATE transactions SET settled_by = ?, updated_at = ? WHERE id = ? AND account_id = ? AND settled_by IS NULL",
            [transfer, _now(), c, cardId]);
      }
      return transfer;
    });
  }

  Future<void> setPendingCancel(String id, String message) => db.execute(
      'UPDATE transactions SET pending_cancel_message = ?, updated_at = ? WHERE id = ?', [message, _now(), id]);

  // ───────── 첨부 사진 ─────────

  Stream<List<Attachment>> watchAttachments(String transactionId) => db
      .watch(
          'SELECT a.*, f.image_path, f.thumb_path AS local_thumb FROM attachments a LEFT JOIN attachment_files f ON f.id = a.id '
          'WHERE a.transaction_id = ? ORDER BY a.sort_order, a.created_at',
          parameters: [transactionId])
      .map((rs) => rs.map(Attachment.new).toList());

  Future<void> addAttachment({required String transactionId, required String imagePath, required String thumbPath, bool isReceipt = false}) async {
    final id = newId();
    await db.writeTransaction((tx) async {
      final order = (await tx.get('SELECT COUNT(*) AS n FROM attachments WHERE transaction_id = ?', [transactionId]))['n'];
      await tx.execute(
        'INSERT INTO attachments (id, household_id, transaction_id, storage_path, thumb_path, is_receipt, sort_order, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        [id, householdId, transactionId, '$householdId/$transactionId/$id.jpg', '$householdId/$transactionId/${id}_thumb.jpg', _b(isReceipt), order, _now()],
      );
      await tx.execute('INSERT INTO attachment_files (id, image_path, thumb_path) VALUES (?, ?, ?)', [id, imagePath, thumbPath]);
    });
  }

  Future<void> deleteAttachment(String id) => db.writeTransaction((tx) async {
        await tx.execute('DELETE FROM attachments WHERE id = ?', [id]);
        await tx.execute('DELETE FROM attachment_files WHERE id = ?', [id]);
      });

  // ───────── 예산 ─────────

  Stream<List<Budget>> watchBudgets() => db
      .watch('SELECT * FROM budgets WHERE household_id = ?', parameters: [householdId])
      .map((rs) => rs.map(Budget.new).toList());

  Future<List<Budget>> budgets() async =>
      (await db.getAll('SELECT * FROM budgets WHERE household_id = ?', [householdId])).map(Budget.new).toList();

  /// 예산 하나를 정한다. amount 가 0 이하면 지운다. month 가 null 이면 '매월'.
  Future<void> setBudget({required String categoryId, YearMonth? month, required Decimal amount}) async {
    final key = month?.key ?? Budget.everyMonthKey;
    await db.writeTransaction((tx) async {
      await tx.execute('DELETE FROM budgets WHERE household_id = ? AND category_id = ? AND year_month_key = ?', [householdId, categoryId, key]);
      if (amount > Decimal.zero) {
        await tx.execute('INSERT INTO budgets (id, household_id, category_id, year_month_key, amount, updated_at) VALUES (?, ?, ?, ?, ?, ?)',
            [newId(), householdId, categoryId, key, DecimalText.encode(amount), _now()]);
      }
    });
  }

  // ───────── 고정 지출 ─────────

  Stream<List<RecurringRule>> watchRecurringRules() => db
      .watch('SELECT * FROM recurring_rules WHERE household_id = ? ORDER BY day_of_month, created_at', parameters: [householdId])
      .map((rs) => rs.map(RecurringRule.new).toList());

  Future<List<RecurringRule>> recurringRules() async =>
      (await db.getAll('SELECT * FROM recurring_rules WHERE household_id = ?', [householdId])).map(RecurringRule.new).toList();

  Future<String> saveRecurringRule({
    String? id,
    required String content,
    required TransactionKind kind,
    required Decimal amount,
    required int dayOfMonth,
    required LocalDay start,
    LocalDay? end,
    required String accountId,
    String? categoryId,
    String memo = '',
    bool isActive = true,
  }) async {
    final now = _now();
    if (id == null) {
      final r = newId();
      await db.execute(
        'INSERT INTO recurring_rules (id, household_id, account_id, category_id, content, kind, amount, day_of_month, start_day_number, '
        'end_day_number, last_generated_day_number, is_active, memo, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?)',
        [r, householdId, accountId, categoryId, content, kind.name, DecimalText.encode(amount), dayOfMonth, start.dayNumber,
          end?.dayNumber, _b(isActive), memo, now, now],
      );
      return r;
    }
    await db.execute(
      'UPDATE recurring_rules SET account_id = ?, category_id = ?, content = ?, kind = ?, amount = ?, day_of_month = ?, '
      'start_day_number = ?, end_day_number = ?, is_active = ?, memo = ?, updated_at = ? WHERE id = ?',
      [accountId, categoryId, content, kind.name, DecimalText.encode(amount), dayOfMonth, start.dayNumber, end?.dayNumber,
        _b(isActive), memo, now, id],
    );
    return id;
  }

  Future<void> deleteRecurringRule(String id) => db.execute('DELETE FROM recurring_rules WHERE id = ?', [id]);

  // ───────── 환율 ─────────

  Stream<List<RateRow>> watchRates() => db.watch(
        "SELECT id, day_number, base, quote, rate, source, 1 AS manual FROM exchange_rates WHERE household_id = ? OR household_id IS NULL "
        'UNION ALL SELECT id, day_number, base, quote, rate, source, 0 AS manual FROM fetched_rates ORDER BY day_number DESC',
        parameters: [householdId],
      ).map((rs) => rs.map((r) => RateRow(r, isManual: r['manual'] == 1)).toList());

  Future<void> setManualRate({required LocalDay day, required CurrencyCode base, required CurrencyCode quote, required Decimal rate}) =>
      db.writeTransaction((tx) async {
        await tx.execute('DELETE FROM exchange_rates WHERE household_id = ? AND day_number = ? AND base = ? AND quote = ?',
            [householdId, day.dayNumber, base.code, quote.code]);
        await tx.execute(
            "INSERT INTO exchange_rates (id, household_id, day_number, base, quote, rate, source, fetched_at) VALUES (?, ?, ?, ?, ?, ?, 'manual', ?)",
            [newId(), householdId, day.dayNumber, base.code, quote.code, DecimalText.encode(rate), _now()]);
      });

  Future<void> deleteManualRate(String id) => db.execute('DELETE FROM exchange_rates WHERE id = ?', [id]);

  /// API에서 받은 환율 저장(같은 날·통화쌍은 덮어쓴다).
  Future<void> saveFetchedRates(Iterable<({LocalDay day, CurrencyCode base, CurrencyCode quote, Decimal rate, String source})> rates) =>
      db.writeTransaction((tx) async {
        for (final r in rates) {
          await tx.execute('DELETE FROM fetched_rates WHERE day_number = ? AND base = ? AND quote = ?', [r.day.dayNumber, r.base.code, r.quote.code]);
          await tx.execute('INSERT INTO fetched_rates (id, day_number, base, quote, rate, source, fetched_at) VALUES (?, ?, ?, ?, ?, ?, ?)',
              [newId(), r.day.dayNumber, r.base.code, r.quote.code, DecimalText.encode(r.rate), r.source, _now()]);
        }
      });

  // ───────── 엑셀 업로드 묶음 ─────────

  Future<String> createImportBatch(String fileName, int rowCount, SqliteWriteContext tx) async {
    final id = newId();
    await tx.execute('INSERT INTO import_batches (id, household_id, file_name, row_count, created_by, created_at) VALUES (?, ?, ?, ?, ?, ?)',
        [id, householdId, fileName, rowCount, userId, _now()]);
    return id;
  }

  // ───────── 서버가 받지 않은 변경 ─────────

  /// 이 기기에 남은, 서버가 받지 않은 변경. 최근 것부터. 가계부와 상관없이 이 기기 전체.
  Stream<List<RejectedUpload>> watchRejectedUploads() =>
      db.watch('SELECT * FROM rejected_uploads ORDER BY created_at DESC').map((rs) => rs.map(RejectedUpload.new).toList());

  Future<void> deleteRejectedUpload(String id) => db.execute('DELETE FROM rejected_uploads WHERE id = ?', [id]);

  Future<void> clearRejectedUploads() => db.execute('DELETE FROM rejected_uploads');

  Stream<List<ImportBatch>> watchImportBatches() => db
      .watch(
          'SELECT b.*, (SELECT COUNT(*) FROM transactions t WHERE t.import_batch_id = b.id) AS remaining FROM import_batches b '
          'WHERE b.household_id = ? ORDER BY b.created_at DESC',
          parameters: [householdId])
      .map((rs) => rs.map(ImportBatch.new).toList());

  // ───────── 가계부 초기화 ─────────

  /// 내가 고칠 수 있는 계좌(서버 can_edit_account 와 같다): 공동 계좌와 내 개인 계좌.
  static const _editableAccounts = "SELECT id FROM accounts WHERE household_id = ? AND (visibility = 'shared' OR owner_id = ?)";

  /// 초기화하면 지워질 거래 수.
  Future<int> resettableTransactionCount() async => (await db.get(
      'SELECT COUNT(*) AS n FROM transactions WHERE household_id = ? AND account_id IN ($_editableAccounts)',
      [householdId, householdId, userId]))['n'] as int;

  /// 가계부 초기화: 거래·첨부 사진·업로드 기록을 지운다. [everything] 이면 고정 지출·예산·계좌까지 지우고
  /// 쓸 계좌가 없으면 현금 계좌 하나를 만든다. 분류와 직접 넣은 환율은 남긴다.
  ///
  /// 서버가 받아 주는 것만 지운다(가계부 주인만 부른다). 다른 구성원의 개인 계좌 거래는 남고, 그 거래가 이체 상대로 쓰는
  /// 공동 계좌도 남긴다(지우면 상대 계좌 없는 이체가 돼 서버가 거부한다).
  ///
  /// 지운 행은 같은 트랜잭션에서 reset_backups 에 남긴다([restoreReset]). 사진 파일은 되돌릴 수 있게 지우지 않고 둔다.
  Future<void> resetLedger({required bool everything, String Function(String ko) name = _same}) async {
    await purgeResetBackups();
    final mine = [householdId, userId];
    await db.writeTransaction((tx) async {
      final saved = <String, Object?>{};
      Future<void> keep(String table, String where, List<Object?> args) async =>
          saved[table] = [for (final r in await tx.getAll('SELECT * FROM $table WHERE $where', args)) {...r}];
      Future<void> remove(String table, String where, List<Object?> args) async {
        await keep(table, where, args);
        await tx.execute('DELETE FROM $table WHERE $where', args);
      }

      const doomed = 'household_id = ? AND account_id IN ($_editableAccounts)';
      const ofDoomed = 'transaction_id IN (SELECT id FROM transactions WHERE $doomed)';
      await remove('attachment_files', 'id IN (SELECT id FROM attachments WHERE $ofDoomed)', [householdId, ...mine]);
      await remove('attachments', ofDoomed, [householdId, ...mine]);
      await remove('transactions', doomed, [householdId, ...mine]);
      await remove(
          'import_batches',
          'household_id = ? AND id NOT IN (SELECT import_batch_id FROM transactions WHERE import_batch_id IS NOT NULL)',
          [householdId]);
      if (everything) {
        await remove('recurring_rules', 'household_id = ? AND (account_id IS NULL OR account_id IN ($_editableAccounts))',
            [householdId, ...mine]);
        await remove('budgets', 'household_id = ?', [householdId]);
        const gone = 'id IN ($_editableAccounts) '
            'AND id NOT IN (SELECT counter_account_id FROM transactions WHERE counter_account_id IS NOT NULL)';
        await keep('accounts', gone, mine);
        final accounts = [for (final r in saved['accounts'] as List) (r as Map)['id'] as String];
        // 남는 계좌가 지울 계좌를 결제 계좌로 가리키지 않게 먼저 푼다.
        final links = <String, String>{};
        for (final id in accounts) {
          const linked = 'payment_account_id = ? AND id IN ($_editableAccounts)';
          for (final r in await tx.getAll('SELECT id FROM accounts WHERE $linked', [id, ...mine])) {
            links[r['id'] as String] = id;
          }
          await tx.execute('UPDATE accounts SET payment_account_id = NULL, updated_at = ? WHERE $linked', [_now(), id, ...mine]);
        }
        saved['payment_links'] = links;
        for (final id in accounts) {
          await tx.execute('DELETE FROM accounts WHERE id = ?', [id]);
        }
        await remove('account_groups',
            'household_id = ? AND id NOT IN (SELECT group_id FROM accounts WHERE group_id IS NOT NULL)', [householdId]);
        if (await tx.getOptional('$_editableAccounts LIMIT 1', mine) == null) {
          final base = (await tx.get('SELECT base_currency FROM households WHERE id = ?', [householdId]))['base_currency'];
          final now = _now(), id = newId();
          await tx.execute(
            'INSERT INTO accounts (id, household_id, name, kind, currency, opening_balance, visibility, owner_id, is_hidden, sort_order, created_at, updated_at) '
            "VALUES (?, ?, ?, 'cash', ?, '0', 'shared', ?, 0, 0, ?, ?)",
            [id, householdId, name('현금'), base, userId, now, now],
          );
          saved['new_account'] = {'id': id, 'updated_at': now};
        }
      }
      // 지운 것이 없으면(이미 빈 가계부) 되돌릴 것도 없다.
      if (saved.entries.any((e) => e.value is List && (e.value as List).isNotEmpty)) {
        await tx.execute('INSERT INTO reset_backups (id, household_id, transaction_count, data, created_at) VALUES (?, ?, ?, ?, ?)',
            [newId(), householdId, (saved['transactions'] as List).length, jsonEncode(saved), _now()]);
      }
    });
  }

  /// 되돌릴 수 있는 초기화(최근 것부터). 지운 내용은 크므로 읽지 않는다.
  Stream<List<ResetBackup>> watchResetBackups() => db
      .watch('SELECT id, transaction_count, created_at FROM reset_backups WHERE household_id = ? ORDER BY created_at DESC',
          parameters: [householdId])
      .map((rs) => rs.map(ResetBackup.new).where((b) => b.until.isAfter(DateTime.now())).toList());

  /// 기한이 지난 초기화 보관분과 그 사진 파일을 지운다.
  Future<void> purgeResetBackups({DateTime? now}) async {
    final limit = (now ?? DateTime.now()).toUtc().subtract(ResetBackup.keep);
    final files = <String>[];
    await db.writeTransaction((tx) async {
      for (final r in await tx.getAll('SELECT id, data, created_at FROM reset_backups')) {
        final at = DateTime.tryParse(r['created_at'] as String? ?? '');
        if (at != null && at.isAfter(limit)) continue;
        files.addAll(_savedFiles((jsonDecode(r['data'] as String) as Map)['attachment_files'] as List? ?? const []));
        await tx.execute('DELETE FROM reset_backups WHERE id = ?', [r['id']]);
      }
    });
    await _deleteLocalFiles(files);
  }

  static Iterable<String> _savedFiles(List<Object?> rows) =>
      rows.cast<Map<String, dynamic>>().expand((r) => [r['image_path'] as String?, r['thumb_path'] as String?].nonNulls);

  /// 초기화를 되돌린다: 지운 행을 같은 id 로 다시 넣는다. 초기화한 뒤에 넣은 기록은 건드리지 않는다.
  /// 되돌린 거래 수와, 되돌리지 못한 거래 수를 돌려준다.
  ///
  /// 서버 규칙에 맞춘다: 새 행의 주인·입력한 사람은 나여야 하고, 고칠 수 없는 계좌(다른 구성원의 개인 계좌)로 가는 이체는 넣을 수 없다.
  /// 서버는 지운 사진 파일을 한 시간 안에 없애므로, 이 기기에 파일이 있는 사진만 새 id·새 경로로 다시 올린다.
  /// [photoFolder]: 앱 업데이트로 앱 폴더 경로가 바뀌었을 때 같은 이름의 파일을 찾을 곳.
  Future<({int restored, int skipped})> restoreReset(String backupId, {String? photoFolder}) async {
    final unused = <String>[];
    final result = await db.writeTransaction((tx) async {
      final backup = await tx.getOptional('SELECT data FROM reset_backups WHERE id = ? AND household_id = ?', [backupId, householdId]);
      if (backup == null) return (restored: 0, skipped: 0);
      final saved = jsonDecode(backup['data'] as String) as Map<String, dynamic>;
      List<Map<String, dynamic>> rows(String table) => [...(saved[table] as List? ?? const []).cast<Map<String, dynamic>>()];
      Future<Set<String>> ids(String sql, List<Object?> args) async => {for (final r in await tx.getAll(sql, args)) r['id'] as String};
      Future<Set<String>> all(String table) => ids('SELECT id FROM $table WHERE household_id = ?', [householdId]);
      Future<void> insert(String table, Map<String, Object?> row) async {
        final columns = [
          'id',
          for (final c in schema.tables.firstWhere((t) => t.name == table).columns)
            if (row.containsKey(c.name)) c.name,
        ];
        await tx.execute('INSERT INTO $table (${columns.join(', ')}) VALUES (${List.filled(columns.length, '?').join(', ')})',
            [for (final c in columns) row[c]]);
      }

      Object? known(Object? id, Set<String> set) => set.contains(id) ? id : null;

      final groups = await all('account_groups');
      for (final r in rows('account_groups')) {
        if (groups.add(r['id'] as String)) await insert('account_groups', r);
      }
      // 결제 계좌는 계좌를 모두 넣은 뒤에 잇는다(서버가 가리키는 계좌를 먼저 찾는다).
      final accounts = await all('accounts');
      final links = {...(saved['payment_links'] as Map? ?? const {}).cast<String, String>()};
      for (final r in rows('accounts')) {
        final id = r['id'] as String;
        if (!accounts.add(id)) continue;
        if (r['payment_account_id'] case final String to) links[id] = to;
        await insert('accounts', {...r, 'owner_id': userId, 'payment_account_id': null, 'group_id': known(r['group_id'], groups)});
      }
      for (final MapEntry(key: id, value: to) in links.entries) {
        if (!accounts.contains(id) || !accounts.contains(to)) continue;
        await tx.execute('UPDATE accounts SET payment_account_id = ?, updated_at = ? WHERE id = ? AND payment_account_id IS NULL',
            [to, _now(), id]);
      }
      final editable = await ids(_editableAccounts, [householdId, userId]);
      final categories = await all('categories');

      final batches = await all('import_batches');
      for (final r in rows('import_batches')) {
        if (batches.add(r['id'] as String)) await insert('import_batches', {...r, 'created_by': userId});
      }
      final rules = await all('recurring_rules');
      for (final r in rows('recurring_rules')) {
        final account = r['account_id'];
        if (rules.contains(r['id']) || (account != null && !editable.contains(account))) continue;
        await insert('recurring_rules', {...r, 'category_id': known(r['category_id'], categories)});
      }
      // 초기화한 뒤 같은 분류·달에 새로 정한 예산이 있으면 그것을 둔다.
      final budgets = {
        for (final r in await tx.getAll('SELECT category_id, year_month_key FROM budgets WHERE household_id = ?', [householdId]))
          (r['category_id'], r['year_month_key']),
      };
      for (final r in rows('budgets')) {
        final category = r['category_id'];
        if (category != null && !categories.contains(category)) continue;
        if (budgets.add((category, r['year_month_key']))) await insert('budgets', r);
      }

      final present = await all('transactions');
      final keys = {
        for (final r in await tx.getAll(
            'SELECT recurring_key FROM transactions WHERE household_id = ? AND recurring_key IS NOT NULL', [householdId]))
          r['recurring_key'],
      };
      final wanted = <String, Map<String, dynamic>>{};
      var skipped = 0;
      for (final r in rows('transactions')) {
        final counter = r['counter_account_id'];
        if (present.contains(r['id']) || (r['recurring_key'] != null && keys.contains(r['recurring_key']))) continue;
        if (!editable.contains(r['account_id']) || (counter != null && !editable.contains(counter))) {
          skipped++;
          continue;
        }
        wanted[r['id'] as String] = r;
      }
      // 다른 거래를 가리키는 거래(선결제한 내역 → 이체, 수수료 → 이체)는 가리키는 거래 뒤에 넣는다.
      final placed = <String>{};
      Future<void> place(String id) async {
        final r = wanted[id];
        if (r == null || !placed.add(id)) return;
        for (final to in [r['settled_by'], r['fee_for']]) {
          if (to is String) await place(to);
        }
        await insert('transactions', {
          ...r,
          'category_id': known(r['category_id'], categories),
          'import_batch_id': known(r['import_batch_id'], batches),
          'settled_by': known(r['settled_by'], present),
          'fee_for': known(r['fee_for'], present),
          'created_by': userId,
        });
        present.add(id);
      }

      for (final id in wanted.keys) {
        await place(id);
      }

      final files = {for (final r in rows('attachment_files')) r['id']: r};
      String? find(Object? path) {
        if (path is! String) return null;
        if (File(path).existsSync()) return path;
        final moved = photoFolder == null ? null : p.join(photoFolder, p.basename(path));
        return moved != null && File(moved).existsSync() ? moved : null;
      }

      for (final r in rows('attachments')) {
        final file = files[r['id']];
        final image = find(file?['image_path']), thumb = find(file?['thumb_path']);
        final transaction = r['transaction_id'];
        if (image == null || !placed.contains(transaction)) {
          unused.addAll([image, thumb].nonNulls);
          continue;
        }
        final id = newId();
        await insert('attachments', {
          ...r,
          'id': id,
          'storage_path': '$householdId/$transaction/$id.jpg',
          'thumb_path': thumb == null ? '' : '$householdId/$transaction/${id}_thumb.jpg',
        });
        await tx.execute('INSERT INTO attachment_files (id, image_path, thumb_path) VALUES (?, ?, ?)', [id, image, thumb]);
      }

      // 초기화가 만든 빈 현금 계좌를 그대로 두었으면 치운다.
      if (saved['new_account'] case {'id': final String id, 'updated_at': final String at}) {
        await tx.execute(
            'DELETE FROM accounts WHERE id = ? AND updated_at = ? '
            'AND NOT EXISTS (SELECT 1 FROM transactions WHERE account_id = ? OR counter_account_id = ?) '
            'AND NOT EXISTS (SELECT 1 FROM recurring_rules WHERE account_id = ?) '
            'AND NOT EXISTS (SELECT 1 FROM accounts WHERE payment_account_id = ?)',
            [id, at, id, id, id, id]);
      }
      await tx.execute('DELETE FROM reset_backups WHERE id = ?', [backupId]);
      return (restored: placed.length, skipped: skipped);
    });
    await _deleteLocalFiles(unused);
    return result;
  }

  /// 업로드 되돌리기: 그 업로드로 들어온 거래를 모두 지운다.
  Future<void> undoImportBatch(String id) async {
    final files = <String>[];
    await db.writeTransaction((tx) async {
      final ids = (await tx.getAll('SELECT id FROM transactions WHERE import_batch_id = ?', [id])).map((r) => r['id'] as String);
      for (final t in ids) {
        files.addAll(await _deleteAttachmentsOf(tx, t));
        await _unsettleBy(tx, t);
      }
      await tx.execute('DELETE FROM transactions WHERE import_batch_id = ?', [id]);
      await tx.execute('DELETE FROM import_batches WHERE id = ?', [id]);
    });
    await _deleteLocalFiles(files);
  }
}
