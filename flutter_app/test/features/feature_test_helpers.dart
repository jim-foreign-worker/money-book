import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_book/core/currency_code.dart';
import 'package:money_book/core/decimal_text.dart';
import 'package:money_book/core/local_day.dart';
import 'package:money_book/core/records.dart';
import 'package:money_book/data/models.dart';
import 'package:money_book/data/providers.dart';
import 'package:money_book/data/repository.dart';
import 'package:money_book/data/schema.dart';
import 'package:powersync/powersync.dart';
// models.dart 와 같은 방법으로 Row 를 만든다.
// ignore: deprecated_member_use
import 'package:powersync/sqlite3_common.dart' as sql show ResultSet, Row;

Decimal d(String s) => Decimal.parse(s);

/// 임시 폴더에 실제 DB 를 연 저장소(비위젯 테스트용: 실제 DB 스트림은 위젯 테스트의 가짜 시간과 맞지 않는다).
class TestLedger {
  TestLedger._(this.dir, this.db, this.repo);

  final Directory dir;
  final PowerSyncDatabase db;
  final LedgerRepository repo;

  static Future<TestLedger> open({CurrencyCode base = CurrencyCode.krw}) async {
    final dir = await Directory.systemTemp.createTemp('mbf');
    final db = PowerSyncDatabase(schema: schema, path: '${dir.path}/test.db');
    await db.initialize();
    final household = await LedgerRepository.ensureDefaults(db, baseCurrency: base);
    return TestLedger._(dir, db, LedgerRepository(db, household));
  }

  Future<void> close() async {
    await db.close();
    await dir.delete(recursive: true);
  }
}

Map<String, Object?> _accountRow(Account a) => {
      'id': a.id, 'group_id': a.groupId, 'name': a.name, 'kind': a.kind.name, 'currency': a.currency.code,
      'opening_balance': DecimalText.encode(a.openingBalance), 'visibility': a.isPrivate ? 'private' : 'shared',
      'is_hidden': a.isHidden ? 1 : 0, 'sort_order': a.sortOrder, 'payment_account_id': a.paymentAccountId, 'owner_id': a.ownerId,
      'pay_day': a.payDay, 'close_day': a.closeDay, 'auto_pay_after': a.autoPayAfter,
    };

sql.Row _row(Map<String, Object?> m) => sql.ResultSet(m.keys.toList(), null, [m.values.toList()]).first;

ResetBackup testResetBackup({required String id, required int count, required String at}) =>
    ResetBackup(_row({'id': id, 'transaction_count': count, 'created_at': at}));

/// 위젯 테스트용 메모리 저장소. 화면이 쓰는 메서드만 구현한다.
class FakeRepo implements LedgerRepository {
  FakeRepo({this.base = CurrencyCode.krw}) {
    saveAccount(name: '현금', kind: AccountKind.cash, currency: base, openingBalance: Decimal.zero);
    for (final (kind, names) in [
      (TransactionKind.expense, ['식비', '기타']),
      (TransactionKind.income, ['월급', '기타']),
    ]) {
      for (final n in names) {
        categories.add(Category(_row({'id': newId(), 'parent_id': null, 'name': n, 'kind': kind.name, 'sort_order': categories.length})));
      }
    }
  }

  final CurrencyCode base;
  final accounts = <Account>[];
  final groups = <AccountGroup>[];
  final categories = <Category>[];
  final txns = <Txn>[];

  /// 다음에 저장하는 거래를 입력한 사람.
  String author = 'me';
  final rates = <RateRow>[];
  final rejected = <RejectedUpload>[];
  final _changes = StreamController<void>.broadcast();

  void _changed() => _changes.add(null);

  Stream<T> _watch<T>(T Function() read) async* {
    yield read();
    await for (final _ in _changes.stream) {
      yield read();
    }
  }

  @override
  String get householdId => 'h';

  @override
  Stream<Household> watchHousehold() =>
      _watch(() => Household(_row({'id': 'h', 'name': '내 가계부', 'base_currency': base.code})));

  @override
  Stream<List<Account>> watchAccounts() => _watch(() => [...accounts]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder)));

  @override
  Stream<List<AccountGroup>> watchGroups() => _watch(() => [...groups]);

  @override
  Stream<List<Category>> watchCategories() => _watch(() => [...categories]);

  @override
  Stream<List<Txn>> watchAllTransactions() => _watch(() => [...txns]);

  final rules = <RecurringRule>[];

  @override
  Stream<List<RecurringRule>> watchRecurringRules() => _watch(() => [...rules]);

  @override
  Stream<List<RateRow>> watchRates() => _watch(() => [...rates]);

  /// 서버가 거부한 변경을 하나 남긴다(sync_upload 가 rejected_uploads 에 쓰는 것과 같은 모양).
  void addRejected({required String table, required String op, required Map<String, Object?> data, required String code}) {
    rejected.add(RejectedUpload(_row({
      'id': newId(),
      'table_name': table,
      'row_id': data['id'] ?? newId(),
      'op': op,
      'data': jsonEncode(data),
      'code': code,
      'message': 'server message',
      'created_at': DateTime.utc(2026, 12, 7, 9).toIso8601String(),
    })));
    _changed();
  }

  @override
  Future<List<Budget>> budgets() async => const [];

  @override
  Stream<List<RejectedUpload>> watchRejectedUploads() => _watch(() => [...rejected]);

  @override
  Future<void> deleteRejectedUpload(String id) async {
    rejected.removeWhere((r) => r.id == id);
    _changed();
  }

  @override
  Future<void> clearRejectedUploads() async {
    rejected.clear();
    _changed();
  }

  @override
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
    final existing = accounts.where((a) => a.id == id).firstOrNull;
    final account = Account(_row({
      'id': id ?? newId(),
      'group_id': groupId,
      'name': name,
      'kind': kind.name,
      'currency': currency.code,
      'opening_balance': DecimalText.encode(openingBalance),
      'visibility': isPrivate ? 'private' : 'shared',
      'is_hidden': isHidden ? 1 : 0,
      'sort_order': sortOrder ?? existing?.sortOrder ?? accounts.length,
      'payment_account_id': existing?.paymentAccountId,
      'pay_day': existing?.payDay,
      'close_day': existing?.closeDay,
      'auto_pay_after': existing?.autoPayAfter,
    }));
    accounts
      ..removeWhere((a) => a.id == account.id)
      ..add(account);
    _changed();
    return account.id;
  }

  @override
  Future<bool> accountHasTransactions(String id) async => txns.any((t) => t.accountId == id || t.counterAccountId == id);

  @override
  Future<void> deleteAccount(String id) async {
    if (await accountHasTransactions(id)) throw StateError('account has transactions');
    accounts.removeWhere((a) => a.id == id);
    _changed();
  }

  @override
  Future<void> reorderAccounts(List<String> ids) async {
    final byId = {for (final a in accounts) a.id: a};
    for (var i = 0; i < ids.length; i++) {
      final a = byId[ids[i]]!;
      await saveAccount(id: a.id, name: a.name, kind: a.kind, currency: a.currency, openingBalance: a.openingBalance,
          groupId: a.groupId, isPrivate: a.isPrivate, isHidden: a.isHidden, sortOrder: i);
    }
  }

  @override
  Future<String> saveGroup({String? id, required String name}) async {
    final g = AccountGroup(_row({'id': id ?? newId(), 'name': name, 'sort_order': groups.length}));
    groups
      ..removeWhere((x) => x.id == g.id)
      ..add(g);
    _changed();
    return g.id;
  }

  @override
  Future<void> deleteGroup(String id) async {
    groups.removeWhere((g) => g.id == id);
    _changed();
  }

  @override
  Future<String> saveTransaction(TxnDraft t, {String? id, String? insertId, dynamic tx}) async {
    final txn = Txn(_row({
      'id': id ?? insertId ?? newId(),
      'account_id': t.accountId,
      'counter_account_id': t.counterAccountId,
      'category_id': t.categoryId,
      'import_batch_id': null,
      'day_number': t.day.dayNumber,
      'kind': t.kind.name,
      'amount': DecimalText.encode(t.amount),
      'incoming_amount': t.incomingAmount == null ? null : DecimalText.encode(t.incomingAmount!),
      'quoted_rate': t.kind == TransactionKind.transfer && t.quotedRate != null ? DecimalText.encode(t.quotedRate!) : null,
      'quoted_rate_unit': t.kind == TransactionKind.transfer ? t.quotedRateUnit?.code : null,
      'fee_for': feeFor[id],
      'content': t.content,
      'memo': t.memo,
      'tags': t.tags.join(','),
      'recurring_key': null,
      'source_message': '',
      'pending_cancel_message': '',
      'refund_pending': t.kind == TransactionKind.expense && t.refundPending ? 1 : 0,
      'original_amount': t.kind == TransactionKind.transfer || t.original == null ? null : DecimalText.encode(t.original!.amount),
      'original_currency': t.kind == TransactionKind.transfer ? null : t.original?.currency.code,
      'billing_pending': t.kind != TransactionKind.transfer && t.original != null && t.billingPending ? 1 : 0,
      'created_by': author,
      'created_at': '',
      'attachment_count': 0,
    }));
    txns
      ..removeWhere((x) => x.id == txn.id)
      ..add(txn);
    _changed();
    return txn.id;
  }

  @override
  Stream<List<Txn>> watchBillingPending() => _watch(() => [for (final t in txns) if (t.billingPending) t]);

  @override
  Future<void> confirmBilling(String id, Decimal amount) async {
    final t = txns.firstWhere((x) => x.id == id);
    await saveTransaction(
        TxnDraft(day: t.day, kind: t.kind, amount: amount, accountId: t.accountId, categoryId: t.categoryId, content: t.content, original: t.original),
        id: id);
  }

  @override
  Future<void> setManualRate({required LocalDay day, required CurrencyCode base, required CurrencyCode quote, required Decimal rate}) async {
    rates.add(RateRow(
      _row({'id': newId(), 'day_number': day.dayNumber, 'base': base.code, 'quote': quote.code, 'rate': DecimalText.encode(rate), 'source': 'manual'}),
      isManual: true,
    ));
    _changed();
  }

  @override
  Future<void> deleteManualRate(String id) async {
    rates.removeWhere((r) => r.id == id);
    _changed();
  }

  // ── 카드 선결제 ──
  /// 결제 계좌(카드 id → 계좌 id)와 갚음 표시(내역 id → 선결제 이체 id).
  @override
  String get userId => 'me';

  /// 다른 사람(예: 자녀)의 개인 계좌로 바꾼다. 나는 보기만 한다.
  void makePrivateOf(String accountId, String owner) {
    final i = accounts.indexWhere((a) => a.id == accountId);
    accounts[i] = Account(_row({..._accountRow(accounts[i]), 'visibility': 'private', 'owner_id': owner, 'is_hidden': 0}));
    _changed();
  }

  final paymentOf = <String, String?>{};
  final settledBy = <String, String>{};

  @override
  Future<void> setPaymentAccount(String cardId, String? paymentAccountId) async {
    paymentOf[cardId] = paymentAccountId;
    final i = accounts.indexWhere((a) => a.id == cardId);
    accounts[i] = Account(_row({..._accountRow(accounts[i]), 'payment_account_id': paymentAccountId}));
    _changed();
  }

  /// 결제일 자동 기록을 켜면 [today] 를 "여기까지 했다"로 둔다(실제 저장소와 같은 규칙).
  LocalDay today = LocalDay.today();

  @override
  Future<void> setCardBilling(String cardId, {int? payDay, int? closeDay, required bool autoPay}) async {
    final i = accounts.indexWhere((a) => a.id == cardId);
    final a = accounts[i];
    final after = !autoPay || payDay == null || closeDay == null ? null : a.autoPayAfter ?? today.dayNumber;
    accounts[i] = Account(_row({..._accountRow(a), 'pay_day': payDay, 'close_day': closeDay, 'auto_pay_after': after}));
    _changed();
  }

  @override
  Stream<List<Txn>> watchUnsettledCardCharges(String cardId, {int? fromDay}) => _watch(() => _unsettled(cardId)
      .where((t) => fromDay == null || t.day.dayNumber >= fromDay)
      .toList());

  Iterable<Txn> _unsettled(String cardId) =>
      txns.where((t) => t.accountId == cardId && t.kind != TransactionKind.transfer && !settledBy.containsKey(t.id));

  @override
  Stream<int> watchOlderUnsettledCount(String cardId, int fromDay) =>
      _watch(() => _unsettled(cardId).where((t) => t.day.dayNumber < fromDay).length);

  @override
  Stream<List<(Txn, int)>> watchCardPrepayments(String cardId) => _watch(() => [
        for (final t in txns.reversed)
          if (t.kind == TransactionKind.transfer && t.counterAccountId == cardId) (t, settledBy.values.where((v) => v == t.id).length),
      ]);

  @override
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
    final id = await saveTransaction(TxnDraft(
      day: day,
      kind: TransactionKind.transfer,
      amount: paidAmount ?? cardAmount,
      incomingAmount: paidAmount == null ? null : cardAmount,
      accountId: paymentAccountId,
      counterAccountId: cardId,
      content: content,
      memo: memo,
    ));
    for (final c in chargeIds) {
      settledBy.putIfAbsent(c, () => id);
    }
    _changed();
    return id;
  }

  @override
  Stream<List<Attachment>> watchAttachments(String transactionId) => Stream.value(const []);

  /// 수수료 지출 id → 딸린 이체 id.
  final feeFor = <String, String>{};

  @override
  Future<Txn?> feeOf(String transferId) async =>
      txns.where((t) => feeFor[t.id] == transferId).firstOrNull;

  @override
  Future<void> setTransferFee(String transferId,
      {required Decimal? amount, required String accountId, required LocalDay day, String? categoryId, String content = ''}) async {
    final old = await feeOf(transferId);
    if (amount == null || amount <= Decimal.zero) {
      if (old != null) await deleteTransactions([old.id]);
      return;
    }
    final id = old?.id ?? newId();
    feeFor[id] = transferId;
    await saveTransaction(
        TxnDraft(day: day, kind: TransactionKind.expense, amount: amount, accountId: accountId, categoryId: categoryId, content: content),
        id: old?.id ?? id);
  }

  @override
  Future<void> deleteTransactions(Iterable<String> ids) async {
    final gone = {...ids, for (final e in feeFor.entries) if (ids.contains(e.value)) e.key};
    feeFor.removeWhere((k, v) => gone.contains(k));
    txns.removeWhere((t) => gone.contains(t.id));
    settledBy.removeWhere((_, v) => gone.contains(v));
    _changed();
  }

  @override
  Future<void> purgeResetBackups({DateTime? now}) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 페이지를 메모리 저장소와 함께 띄운다(언어는 한국어 = 키 그대로).
Future<void> pumpPage(WidgetTester tester, FakeRepo repo, Widget page, {Size size = const Size(400, 800)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [repositoryProvider.overrideWithValue(repo)],
    child: MaterialApp(locale: const Locale('ko'), home: page),
  ));
  await tester.pumpAndSettle();
}
