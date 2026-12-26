import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/currency_code.dart';
import '../../core/ledger/card_billing.dart';
import '../../core/ledger/statistics.dart';
import '../../core/local_day.dart';
import '../../core/money.dart';
import '../../core/records.dart';
import '../../data/account_usage.dart';
import '../../data/card_bills.dart';
import '../../data/ledger_snapshot.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../l10n/tr.dart';
import '../../ui/components.dart';
import '../../ui/amount_input.dart';
import 'balance_adjust.dart';
import 'card_prepay.dart';

/// 계좌 종류 이름(앱 언어). DB 에는 enum name 만 저장한다.
String accountKindTitle(BuildContext context, AccountKind kind) => tr(context, switch (kind) {
      AccountKind.cash => '현금',
      AccountKind.bank => '은행',
      AccountKind.creditCard => '신용카드',
      AccountKind.checkCard => '체크카드',
      AccountKind.prepaidCard => '선불카드',
      AccountKind.savings => '저축',
      AccountKind.investment => '투자',
      AccountKind.overdraft => '마이너스 통장',
      AccountKind.loan => '대출',
      AccountKind.insurance => '보험',
      AccountKind.other => '기타',
    });

IconData accountKindIcon(AccountKind kind) => switch (kind) {
      AccountKind.cash => Icons.payments_outlined,
      AccountKind.bank => Icons.account_balance_outlined,
      AccountKind.creditCard => Icons.credit_card,
      AccountKind.checkCard => Icons.credit_card_outlined,
      AccountKind.prepaidCard => Icons.contactless_outlined,
      AccountKind.savings => Icons.savings_outlined,
      AccountKind.investment => Icons.trending_up,
      AccountKind.overdraft => Icons.money_off_outlined,
      AccountKind.loan => Icons.south_west,
      AccountKind.insurance => Icons.shield_outlined,
      AccountKind.other => Icons.grid_view,
    };

/// 자산 화면의 묶음(그룹). 기본 그룹은 계좌 종류이고, 사용자가 만든 그룹(account_groups)에 넣은 계좌는 그쪽에 들어간다.
/// 순서: 기본 그룹(종류 순서, 기타 제외) → 사용자 그룹 → 기타.
sealed class AccountSection {
  const AccountSection();
}

class KindSection extends AccountSection {
  const KindSection(this.kind);
  final AccountKind kind;
  @override
  bool operator ==(Object other) => other is KindSection && other.kind == kind;
  @override
  int get hashCode => kind.hashCode;
}

class CustomSection extends AccountSection {
  const CustomSection(this.group);
  final AccountGroup group;
  @override
  bool operator ==(Object other) => other is CustomSection && other.group.id == group.id;
  @override
  int get hashCode => group.id.hashCode;
}

/// 계좌가 속하는 묶음. 그룹이 지워졌으면 종류의 기본 그룹으로 돌아간다.
AccountSection sectionOf(Account account, List<AccountGroup> groups) {
  final group = groups.where((g) => g.id == account.groupId).firstOrNull;
  return group == null ? KindSection(account.kind) : CustomSection(group);
}

/// 화면 순서대로 모든 묶음(비어 있는 것 포함).
List<AccountSection> allSections(List<AccountGroup> groups) => [
      for (final k in AccountKind.values)
        if (k != AccountKind.other) KindSection(k),
      for (final g in groups) CustomSection(g),
      const KindSection(AccountKind.other),
    ];

/// 자산 화면. 잔액은 계좌 통화로, 총자산은 오늘 환율로 환산한다. Swift AccountsView 대응.
class AccountsPage extends ConsumerStatefulWidget {
  const AccountsPage({super.key});

  @override
  ConsumerState<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends ConsumerState<AccountsPage> {
  /// 맨 아래 '숨긴 자산' 묶음을 펼쳤는가.
  bool _showHidden = false;

  /// 편집 모드: 계좌 삭제·순서 변경·숨기기.
  bool _editing = false;

  /// 편집 중 화면에 바로 반영할 순서(저장이 스트림으로 돌아오기 전 깜빡임 방지).
  List<String>? _order;

  @override
  Widget build(BuildContext context) {
    final txns = ref.watch(allTransactionsProvider);
    final groups = ref.watch(groupsProvider).value ?? const <AccountGroup>[];
    final rules = ref.watch(recurringRulesProvider);
    return Scaffold(
      appBar: AppBar(
        leading: _editing
            ? IconButton(
                key: const Key('accounts.doneEditing'),
                icon: const Icon(Icons.close),
                tooltip: tr(context, '완료'),
                onPressed: () => setState(() => _editing = false),
              )
            : null,
        title: Text(tr(context, '자산')),
        actions: _editing
            ? [
                IconButton(
                  icon: const Icon(Icons.add),
                  tooltip: tr(context, '계좌 추가'),
                  onPressed: () => _openEditor(null, hasTransactions: false),
                ),
              ]
            : [
                IconButton(
                  key: const Key('accounts.edit'),
                  icon: const Icon(Icons.edit_outlined),
                  tooltip: tr(context, '편집'),
                  onPressed: _startEditing,
                ),
                IconButton(
                  icon: const Icon(Icons.add),
                  tooltip: tr(context, '계좌 추가'),
                  onPressed: () => _openEditor(null, hasTransactions: false),
                ),
                PopupMenuButton<String>(
                  onSelected: _onMenu,
                  itemBuilder: (c) => [
                    CheckedPopupMenuItem(value: 'hidden', checked: _showHidden, child: Text(tr(c, '숨긴 계좌 보기'))),
                    PopupMenuItem(value: 'order', child: Text(tr(c, '순서 바꾸기'))),
                    PopupMenuItem(value: 'groups', child: Text(tr(c, '그룹 관리'))),
                  ],
                ),
              ],
      ),
      body: SnapshotBuilder(
        builder: (context, snap) => asyncView(txns, (all) {
          final balances = snap.balances(all);
          final used = <String>{for (final t in all) t.accountId, ...all.map((t) => t.counterAccountId).whereType<String>()};
          // 체크카드 거래가 빠지는 은행도 쓰는 계좌다(지우거나 통화를 바꾸면 잔액이 틀어진다).
          used.addAll([for (final a in snap.accounts) if (used.contains(a.id)) ?snap.debitAccountOf(a)?.id]);
          final bills = {for (final b in cardBillOutlooks(snap, all, balances, LocalDay.today())) b.card.id: b};
          // 고정 지출을 아직 못 읽었으면 권하지 않는다(쓰는 계좌를 잘못 권하지 않게).
          final unused = !rules.hasValue
              ? const <UnusedAccount>[]
              : unusedAccounts(snap, all, balances,
                  today: LocalDay.today(),
                  userId: ref.read(repositoryProvider).userId,
                  recurringAccountIds: {for (final r in rules.value ?? const <RecurringRule>[]) if (r.isActive) ?r.accountId});
          final content = _editing ? _editList(snap, groups, used) : _list(context, snap, groups, balances, used, bills, unused);
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: content),
          );
        }),
      ),
    );
  }

  void _startEditing() => setState(() {
        _editing = true;
        _order = null;
      });

  void _onMenu(String value) {
    switch (value) {
      case 'order':
        _startEditing();
      case 'hidden':
        setState(() => _showHidden = !_showHidden);
      case 'groups':
        showFormPage<void>(context, (_) => const AccountGroupsPage());
    }
  }

  Widget _list(BuildContext context, LedgerSnapshot snap, List<AccountGroup> groups, Map<String, Decimal> balances,
      Set<String> used, Map<String, CardBillOutlook> bills, List<UnusedAccount> unused) {
    final today = LocalDay.today();
    final base = snap.baseCurrency;
    NetWorth worthOf(Iterable<Account> list) => BalanceCalculator.netWorth(
          balances: balances,
          accounts: list.map((a) => a.record).toList(),
          baseCurrency: base,
          rates: snap.rateTable,
          on: today,
        );

    // 총자산은 숨긴 계좌도 포함한다(Swift 와 같음). 숨긴 계좌는 맨 아래 묶음에 접어 둔다.
    final worth = worthOf(snap.accounts);
    final liabilities = snap.accounts.where((a) => a.kind.isLiability).toList();
    final visible = snap.accounts.where((a) => !a.isHidden).toList();
    final hidden = snap.accounts.where((a) => a.isHidden).toList();
    final theme = Theme.of(context);

    final sections = <(Widget header, List<Account> members)>[];
    for (final section in allSections(groups)) {
      final members = visible.where((a) => sectionOf(a, groups) == section).toList();
      if (members.isEmpty) continue;
      final header = switch (section) {
        KindSection(:final kind) => _sectionHeader(context, Icon(accountKindIcon(kind), size: 18),
            accountKindTitle(context, kind), worthOf(members), liability: kind.isLiability),
        CustomSection(:final group) =>
          _sectionHeader(context, const Icon(Icons.folder_outlined, size: 18), group.name, worthOf(members)),
      };
      sections.add((header, members));
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        for (final b in bills.values)
          if (b.shortfall != null) _shortfallBanner(context, b),
        Card(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr(context, '총자산 (오늘 환율)'),
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline)),
              const SizedBox(height: 4),
              AmountText(Money(worth.total, worth.baseCurrency),
                  key: const Key('accounts.netWorth'),
                  style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
              if (liabilities.isNotEmpty) ...[
                const SizedBox(height: 8),
                _summaryLine(context, tr(context, '자산'),
                    worthOf(snap.accounts.where((a) => !a.kind.isLiability)).total, base, null),
                _summaryLine(context, tr(context, '부채'), worthOf(liabilities).total, base, TransactionKind.expense),
              ],
              if (worth.missingCurrencies.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  tr(context, '환율이 없어 빠진 통화: %@', [worth.missingCurrencies.map((c) => c.code).join(', ')]),
                  style: theme.textTheme.bodySmall?.copyWith(color: Colors.orange),
                ),
              ],
            ]),
          ),
        ),
        for (final (header, members) in sections) ...[
          header,
          for (final account in members)
            _row(context, snap, account, balances[account.id] ?? account.openingBalance, used,
                inCustomGroup: sectionOf(account, groups) is CustomSection, bill: bills[account.id]),
        ],
        if (unused.isNotEmpty || hidden.isNotEmpty) const Divider(height: 32),
        if (unused.isNotEmpty)
          ListTile(
            key: const Key('accounts.unused'),
            leading: const Icon(Icons.inventory_2_outlined),
            title: Text(tr(context, '오래 안 쓴 자산 %lld개', [unused.length])),
            subtitle: Text(tr(context, '90일 넘게 거래가 없습니다. 골라서 숨길 수 있습니다.')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _openUnused(unused),
          ),
        if (hidden.isNotEmpty)
          ListTile(
            key: const Key('accounts.hidden'),
            leading: const Icon(Icons.visibility_off_outlined),
            title: Text(tr(context, '숨긴 자산 %lld개', [hidden.length])),
            trailing: Icon(_showHidden ? Icons.expand_less : Icons.expand_more),
            onTap: () => setState(() => _showHidden = !_showHidden),
          ),
        if (_showHidden)
          for (final account in hidden)
            _row(context, snap, account, balances[account.id] ?? account.openingBalance, used,
                inCustomGroup: true, bill: bills[account.id]),
      ],
    );
  }

  Widget _summaryLine(BuildContext context, String label, Decimal value, CurrencyCode base, TransactionKind? kind) => Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Row(children: [
          Expanded(child: Text(label, style: Theme.of(context).textTheme.bodyMedium)),
          AmountText(Money(value, base), kind: kind),
        ]),
      );

  Widget _sectionHeader(BuildContext context, Widget icon, String title, NetWorth subtotal, {bool liability = false}) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 24, 6), // 오른쪽 24 = ListTile 끝 여백(M3),
      child: Row(children: [
        IconTheme(data: IconThemeData(color: color), child: icon),
        const SizedBox(width: 8),
        Expanded(
          child: Row(children: [
            Flexible(child: Text(title, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall?.copyWith(color: color))),
            if (liability) ...[
              const SizedBox(width: 6),
              Text(tr(context, '부채'), style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.outline)),
            ],
          ]),
        ),
        const SizedBox(width: 12),
        AmountText(Money(subtotal.total, subtotal.baseCurrency),
            kind: subtotal.total < Decimal.zero ? TransactionKind.expense : null,
            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
      ]),
    );
  }

  /// 결제 계좌 잔액이 다가오는 카드 대금보다 적을 때 맨 위에 띄우는 경고.
  Widget _shortfallBanner(BuildContext context, CardBillOutlook b) {
    final scheme = Theme.of(context).colorScheme;
    final payment = b.payment!;
    return Card(
      key: ValueKey('accounts.shortfall.${b.card.id}'),
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      color: scheme.errorContainer,
      child: ListTile(
        leading: Icon(Icons.warning_amber_rounded, color: scheme.onErrorContainer),
        title: Text(
          tr(context, '%@ 결제 계좌 잔액 부족', [b.card.name]),
          style: TextStyle(color: scheme.onErrorContainer, fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          tr(context, '%@ %@ 결제 예정 · %@ 잔액이 %@ 모자랍니다', [
            dayTitle(context, b.statement.payDate),
            formatMoney(context, Money(b.amount, b.card.currency)),
            payment.name,
            formatMoney(context, Money(b.shortfall!, payment.currency)),
          ]),
          style: TextStyle(color: scheme.onErrorContainer),
        ),
        onTap: () => _openEditor(b.card, hasTransactions: true),
      ),
    );
  }

  Widget _row(BuildContext context, LedgerSnapshot snap, Account account, Decimal balance, Set<String> used,
      {required bool inCustomGroup, CardBillOutlook? bill}) {
    final theme = Theme.of(context);
    final hasTransactions = used.contains(account.id);
    final bank = snap.debitAccountOf(account);
    final needsLink = !cardLinkReady(account.kind,
        paymentId: account.paymentAccountId, currency: account.currency, payDay: account.payDay, closeDay: account.closeDay, accounts: snap.accounts);
    final subtitle = <String>[
      account.currency.code,
      if (inCustomGroup) accountKindTitle(context, account.kind),
      if (account.isHidden) tr(context, '숨김'),
      if (bank != null) tr(context, '%@에서 바로 빠짐', [bank.name]),
      if (bill != null)
        tr(context, '%@ 결제 %@', [dayTitle(context, bill.statement.payDate), formatMoney(context, Money(bill.amount, account.currency))]),
    ].join(' · ');
    return Opacity(
      opacity: account.isHidden ? 0.5 : 1,
      child: ListTile(
        leading: Icon(accountKindIcon(account.kind)),
        title: Row(children: [
          Flexible(child: Text(account.name, overflow: TextOverflow.ellipsis)),
          if (account.isPrivate) ...[
            const SizedBox(width: 6),
            Tooltip(
              message: tr(context, '개인 계좌'),
              child: Icon(Icons.lock_outline, size: 16, color: theme.colorScheme.outline),
            ),
          ],
        ]),
        subtitle: needsLink
            ? Text.rich(TextSpan(text: '$subtitle · ', children: [
                TextSpan(
                  text: account.kind == AccountKind.creditCard
                      ? tr(context, '결제 계좌와 결제일을 정하세요')
                      : tr(context, '연결 계좌를 정하세요'),
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ]))
            : Text(subtitle),
        // 연결된 체크카드의 돈은 은행 계좌에 있으므로 0 을 따로 보여 주지 않는다.
        trailing: bank != null && balance == Decimal.zero
            ? null
            : AmountText(Money(balance, account.currency),
                kind: balance < Decimal.zero ? TransactionKind.expense : null,
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600, letterSpacing: 0)),
        onTap: () => _openEditor(account, hasTransactions: hasTransactions),
        onLongPress: _startEditing,
      ),
    );
  }

  Future<void> _openEditor(Account? account, {required bool hasTransactions, AccountKind? initialKind}) {
    final base = ref.read(householdProvider).value?.baseCurrency ?? CurrencyCode.krw;
    return showFormPage<void>(
      context,
      (_) => AccountEditorPage(
          account: account, defaultCurrency: base, hasTransactions: hasTransactions, initialKind: initialKind),
    );
  }

  /// 편집 모드: 그룹마다 계좌를 놓고(숨긴 계좌 포함) 삭제·숨기기·끌어서 순서 바꾸기.
  /// 순서는 그룹 안에서만 옮기고, 저장할 때는 화면 순서 그대로 모든 계좌의 순서를 다시 매긴다.
  Widget _editList(LedgerSnapshot snap, List<AccountGroup> groups, Set<String> used) {
    final order = _order;
    final accounts = [...snap.accounts];
    if (order != null) {
      int rank(Account a) {
        final i = order.indexOf(a.id);
        return i < 0 ? order.length : i;
      }
      accounts.sort((a, b) => rank(a).compareTo(rank(b)));
    }
    // 머리글과 계좌를 한 목록으로 잇는다. 계좌를 다른 머리글 아래로 끌어 놓으면 그 그룹으로 옮겨진다.
    // 비어 있는 그룹도 머리글을 보여 줘야 그리로 끌어 넣을 수 있다.
    final rows = <Object>[
      for (final section in allSections(groups)) ...[
        section,
        ...accounts.where((a) => sectionOf(a, groups) == section),
      ],
    ];
    final theme = Theme.of(context);
    final userId = ref.read(repositoryProvider).userId;

    Future<void> move(int from, int to) async {
      final account = rows[from] as Account;
      final moved = [...rows];
      moved.insert(to, moved.removeAt(from));
      if (moved.first is Account) return; // 맨 위 머리글보다 위에는 놓지 않는다
      final target = moved.sublist(0, moved.indexOf(account)).lastWhere((r) => r is AccountSection) as AccountSection;
      if (target != sectionOf(account, groups)) {
        if (!account.canEdit(userId)) {
          showMessage(context, tr(context, '다른 사람의 개인 계좌는 그룹을 바꿀 수 없습니다.'));
          return;
        }
        // 카드로 바꾸는데 연결 계좌가 없으면 편집기를 열어 정하게 한다(저장해야 바뀐다).
        if (target case KindSection(:final kind)
            when kind != account.kind &&
                !cardLinkReady(kind,
                    paymentId: account.paymentAccountId,
                    currency: account.currency,
                    payDay: account.payDay,
                    closeDay: account.closeDay,
                    accounts: snap.accounts)) {
          await _openEditor(account, hasTransactions: used.contains(account.id), initialKind: kind);
          return;
        }
        await _moveToSection(account, target);
      }
      final ids = [for (final r in moved) if (r is Account) r.id];
      if (!mounted) return;
      setState(() => _order = ids);
      await ref.read(repositoryProvider).reorderAccounts(ids);
    }

    Widget header(AccountSection section, bool empty) => Padding(
          key: ValueKey(switch (section) {
            KindSection(:final kind) => 'section.kind.${kind.name}',
            CustomSection(:final group) => 'section.group.${group.id}',
          }),
          padding: EdgeInsets.fromLTRB(16, empty ? 10 : 16, 16, 4),
          child: Text(
            switch (section) {
              KindSection(:final kind) => accountKindTitle(context, kind),
              CustomSection(:final group) => group.name,
            },
            style: theme.textTheme.titleSmall?.copyWith(color: empty ? theme.colorScheme.outline : theme.colorScheme.primary),
          ),
        );

    return ReorderableListView(
      padding: const EdgeInsets.only(bottom: 24),
      buildDefaultDragHandles: false,
      header: SectionFooter(tr(context, '화살표로 위아래 순서를 바꾸세요. 오른쪽 손잡이를 끌면 다른 그룹으로도 옮길 수 있고, 빼기를 누르면 삭제합니다.')),
      onReorderItem: move,
      children: [
        for (final (i, row) in rows.indexed)
          if (row is AccountSection)
            header(row, i + 1 >= rows.length || rows[i + 1] is! Account)
          else if (row is Account)
            ListTile(
              key: ValueKey(row.id),
              leading: IconButton(
                icon: const Icon(Icons.remove_circle, color: Colors.red),
                tooltip: tr(context, '삭제'),
                onPressed: () => _deleteAccount(row, hasTransactions: used.contains(row.id)),
              ),
              title: Text(row.name,
                  overflow: TextOverflow.ellipsis,
                  style: row.isHidden ? TextStyle(color: theme.colorScheme.outline) : null),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  key: ValueKey('accounts.up.${row.id}'),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.arrow_upward),
                  tooltip: tr(context, '위로 이동'),
                  onPressed: rows[i - 1] is Account ? () => move(i, i - 1) : null,
                ),
                IconButton(
                  key: ValueKey('accounts.down.${row.id}'),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.arrow_downward),
                  tooltip: tr(context, '아래로 이동'),
                  onPressed: i + 1 < rows.length && rows[i + 1] is Account ? () => move(i, i + 1) : null,
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: Icon(row.isHidden ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                  color: theme.colorScheme.outline,
                  tooltip: row.isHidden ? tr(context, '숨김 해제') : tr(context, '숨기기'),
                  onPressed: () => _setHidden(row, !row.isHidden),
                ),
                ReorderableDragStartListener(
                  index: i,
                  child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.drag_handle)),
                ),
              ]),
            ),
      ],
    );
  }

  /// 끌어 옮긴 그룹을 계좌에 저장한다. 기본 그룹이면 종류가 바뀌고 내 그룹에서 빠지며, 내 그룹이면 종류는 그대로다.
  /// 편집기와 같이, 카드가 아닌 종류가 되면 결제 계좌를 지운다.
  Future<void> _moveToSection(Account a, AccountSection target) async {
    final (kind, groupId) = switch (target) {
      KindSection(:final kind) => (kind, null),
      CustomSection(:final group) => (a.kind, group.id),
    };
    final repo = ref.read(repositoryProvider);
    await repo.saveAccount(
      id: a.id,
      name: a.name,
      kind: kind,
      currency: a.currency,
      openingBalance: a.openingBalance,
      groupId: groupId,
      isPrivate: a.isPrivate,
      isHidden: a.isHidden,
    );
    if (!needsPaymentAccount(kind) && a.paymentAccountId != null) await repo.setPaymentAccount(a.id, null);
  }

  /// 오래 안 쓴 계좌를 골라 한꺼번에 숨긴다.
  Future<void> _openUnused(List<UnusedAccount> unused) async {
    final chosen = await showFormPage<List<Account>>(context, (_) => UnusedAccountsPage(unused: unused));
    if (chosen == null || chosen.isEmpty) return;
    for (final a in chosen) {
      await _setHidden(a, true);
    }
    if (mounted) showMessage(context, tr(context, '숨겼습니다. 자산 화면 맨 아래에서 다시 볼 수 있습니다.'));
  }

  Future<void> _setHidden(Account a, bool hidden) => ref.read(repositoryProvider).saveAccount(
        id: a.id,
        name: a.name,
        kind: a.kind,
        currency: a.currency,
        openingBalance: a.openingBalance,
        groupId: a.groupId,
        isPrivate: a.isPrivate,
        isHidden: hidden,
      );

  /// 거래가 있는 계좌는 지우지 않는다(숨기기로 대신). 저장소가 한 번 더 확인한다.
  Future<void> _deleteAccount(Account a, {required bool hasTransactions}) async {
    final blocked = tr(context, '거래가 있는 계좌는 삭제할 수 없습니다. 대신 숨기기를 쓰세요.');
    if (hasTransactions) {
      showMessage(context, blocked);
      return;
    }
    final ok = await confirmDialog(
      context,
      title: tr(context, "'%@' 삭제", [a.name]),
      message: tr(context, '이 계좌를 쓰는 고정 지출도 함께 삭제됩니다.'),
      confirm: tr(context, '삭제'),
      destructive: true,
    );
    if (!ok || !mounted) return;
    final repo = ref.read(repositoryProvider);
    try {
      if (await repo.accountHasTransactions(a.id)) {
        if (mounted) showMessage(context, blocked);
        return;
      }
      await repo.deleteAccount(a.id);
    } catch (e) {
      if (mounted) showMessage(context, '$e');
    }
  }
}

/// 계좌 추가·수정. Swift AccountEditorView 대응 + 그룹·개인 계좌.
class AccountEditorPage extends ConsumerStatefulWidget {
  const AccountEditorPage(
      {super.key, required this.account, required this.defaultCurrency, required this.hasTransactions, this.initialKind});

  /// 처음 고른 종류(편집 목록에서 카드 그룹으로 끌어 왔을 때). 그 종류의 기본 그룹에 넣는다.
  final AccountKind? initialKind;
  final Account? account;
  final CurrencyCode defaultCurrency;
  final bool hasTransactions;

  @override
  ConsumerState<AccountEditorPage> createState() => _AccountEditorPageState();
}

class _AccountEditorPageState extends ConsumerState<AccountEditorPage> {
  late final TextEditingController _name;
  late final TextEditingController _opening;
  late CurrencyCode _currency;
  late AccountKind _kind;
  late bool _isHidden;
  late bool _isPrivate;
  String? _groupId;
  String? _paymentId;
  int? _payDay;
  int? _closeDay;
  bool _autoPay = false;
  bool _saving = false;

  /// 화면을 연 뒤 잔액 수정(기록 없이 맞추기)으로 시작 잔액이 바뀌면 입력칸도 따라가게 기억해 둔다.
  Decimal? _openingSeen;

  Account? get account => widget.account;

  bool _openingShown = false;

  /// 시작 잔액은 앱 언어의 천 단위 기호로 보여 준다(언어는 initState 에서 읽을 수 없다).
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_openingShown) return;
    _openingShown = true;
    final a = account;
    if (a != null) _opening.text = AmountSeparators.of(context).format(a.openingBalance);
  }

  @override
  void initState() {
    super.initState();
    final a = account;
    _name = TextEditingController(text: a?.name ?? '');
    _opening = TextEditingController(text: '0');
    _openingSeen = a?.openingBalance;
    _currency = a?.currency ?? widget.defaultCurrency;
    _kind = widget.initialKind ?? a?.kind ?? AccountKind.bank;
    _isHidden = a?.isHidden ?? false;
    _isPrivate = a?.isPrivate ?? false;
    _groupId = widget.initialKind == null ? a?.groupId : null;
    _paymentId = a?.paymentAccountId;
    _payDay = a?.payDay;
    _closeDay = a?.closeDay;
    // 결제일 자동 기록은 기본으로 켠다. 카드 설정을 마친 뒤 일부러 끈 카드만 꺼진 채로 둔다.
    _autoPay = a?.autoPayAfter != null || a?.billing == null || a?.paymentAccountId == null;
  }

  @override
  void dispose() {
    _name.dispose();
    _opening.dispose();
    super.dispose();
  }

  bool get _valid => _name.text.trim().isNotEmpty && AmountSeparators.of(context).parse(_opening.text) != null && _linkReady;

  bool get _showsOpening => _kind != AccountKind.checkCard || (_openingSeen ?? Decimal.zero) != Decimal.zero;

  bool get _linkReady => cardLinkReady(_kind,
      paymentId: _paymentId,
      currency: widget.hasTransactions ? account!.currency : _currency,
      payDay: _payDay,
      closeDay: _closeDay,
      accounts: ref.read(accountsProvider).value ?? const []);

  /// 체크카드의 연결 계좌를 고르면 카드 통화도 그 계좌를 따른다(거래가 있으면 통화가 같은 계좌만 보인다).
  void _pickDebitAccount(String? id) => setState(() {
        _paymentId = id;
        final bank = ref.read(accountsProvider).value?.where((a) => a.id == id).firstOrNull;
        if (bank != null && !widget.hasTransactions) _currency = bank.currency;
      });

  @override
  Widget build(BuildContext context) {
    final groups = ref.watch(groupsProvider).value ?? const <AccountGroup>[];
    ref.watch(accountsProvider); // _linkReady 가 읽는다
    final locked = widget.hasTransactions;
    final live = _live;
    final linkedCard = live != null && ref.watch(snapshotProvider).value?.debitAccountOf(live) != null;
    final note = Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.outline);
    const gap = SizedBox(height: 12);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.close), tooltip: tr(context, '취소'), onPressed: () => Navigator.pop(context)),
        title: Text(account == null ? tr(context, '계좌 추가') : tr(context, '계좌 수정')),
        actions: [TextButton(onPressed: _valid && !_saving ? _save : null, child: Text(tr(context, '저장')))],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            key: const Key('accountEditor.name'),
            controller: _name,
            autofocus: account == null,
            decoration: InputDecoration(labelText: tr(context, '이름')),
            onChanged: (_) => setState(() {}),
          ),
          if (account != null && !linkedCard) ...[gap, _balanceTile(context)],
          gap,
          DropdownButtonFormField<String>(
            key: ValueKey('accountEditor.group.${_groupValue(groups)}.$_pickerResets'),
            initialValue: _groupValue(groups),
            isExpanded: true,
            decoration: InputDecoration(labelText: tr(context, '그룹')),
            items: [
              for (final k in AccountKind.values)
                DropdownMenuItem(value: 'kind:${k.name}', child: _choice(Icon(accountKindIcon(k), size: 18), accountKindTitle(context, k))),
              for (final g in groups)
                DropdownMenuItem(value: 'group:${g.id}', child: _choice(const Icon(Icons.folder_outlined, size: 18), g.name)),
              DropdownMenuItem(value: _newGroup, child: _choice(const Icon(Icons.add, size: 18), tr(context, '새 그룹 만들기'))),
            ],
            onChanged: (v) => _pickGroup(v, groups),
          ),
          if (_inCustomGroup(groups)) ...[
            gap,
            DropdownButtonFormField<AccountKind>(
              key: const Key('accountEditor.kind'),
              initialValue: _kind,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr(context, '종류')),
              items: [
                for (final k in AccountKind.values)
                  DropdownMenuItem(value: k, child: _choice(Icon(accountKindIcon(k), size: 18), accountKindTitle(context, k))),
              ],
              onChanged: (k) => setState(() => _kind = k ?? _kind),
            ),
            const SizedBox(height: 6),
            Text(tr(context, '직접 만든 그룹의 계좌도 종류에 따라 아이콘과 자산·부채 계산이 정해집니다.'), style: note),
          ],
          if (_kind.isLiability) ...[
            const SizedBox(height: 6),
            Text(tr(context, '부채 계좌입니다. 갚을 금액은 시작 잔액에 마이너스(-)로 넣으세요.'), style: note),
          ],
          if (_kind == AccountKind.checkCard) ...[
            gap,
            PaymentAccountField(
              cardId: account?.id,
              value: _paymentId,
              currency: locked ? account!.currency : null,
              label: tr(context, '연결된 은행 계좌'),
              onChanged: _pickDebitAccount,
            ),
            const SizedBox(height: 6),
            Text(tr(context, '이 카드로 쓴 돈은 연결된 은행 계좌 잔액에서 바로 빠집니다.'), style: note),
          ],
          if (!_linkReady) ...[
            const SizedBox(height: 6),
            Text(
              _kind == AccountKind.creditCard
                  ? tr(context, '결제 계좌, 결제일, 이용 기간 마감일을 정해야 저장할 수 있습니다. 은행 계좌가 없으면 먼저 추가하세요.')
                  : tr(context, '통화가 같은 은행 계좌를 연결해야 저장할 수 있습니다. 은행 계좌가 없으면 먼저 추가하세요.'),
              key: const Key('accountEditor.linkNeeded'),
              style: note?.copyWith(color: Theme.of(context).colorScheme.error),
            ),
          ],
          if (canPrepay(_kind)) ...[
            gap,
            PaymentAccountField(cardId: account?.id, value: _paymentId, onChanged: (v) => setState(() => _paymentId = v)),
            const SizedBox(height: 6),
            Text(tr(context, '카드 대금이 빠져나가는 계좌입니다. 선결제할 때 이 계좌에서 카드로 이체한 것으로 기록합니다.'), style: note),
            gap,
            ..._billingFields(context, note),
            if (account != null && canPrepay(account!.kind) && account!.canEdit(ref.watch(repositoryProvider).userId)) ...[
              gap,
              _prepayTile(context),
            ],
          ],
          gap,
          CurrencyField(
            label: tr(context, '통화'),
            value: _currency,
            enabled: !locked,
            onChanged: (c) => setState(() => _currency = c),
          ),
          if (locked) ...[
            const SizedBox(height: 6),
            Text(tr(context, '거래가 있는 계좌는 통화를 바꿀 수 없습니다.'), style: note),
          ],
          // 체크카드는 자기 잔액이 없다. 전에 넣어 둔 시작 잔액이 있을 때만 고칠 수 있게 보여 준다.
          if (_showsOpening) ...[
            gap,
            TextField(
              key: const Key('accountEditor.opening'),
              controller: _opening,
              keyboardType: const TextInputType.numberWithOptions(signed: true, decimal: true),
              inputFormatters: [AmountInputFormatter(AmountSeparators.of(context), allowNegative: true)],
              decoration: InputDecoration(labelText: tr(context, '시작 잔액'), suffixText: _currency.code),
              onChanged: (_) => setState(() {}),
            ),
          ],
          gap,
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr(context, '개인 계좌')),
            subtitle: Text(tr(context, '나만 보는 계좌입니다. 가족에게는 이 계좌와 잔액이 보이지 않습니다.')),
            value: _isPrivate,
            onChanged: (v) => setState(() => _isPrivate = v),
          ),
          if (account != null)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr(context, '숨기기')),
              value: _isHidden,
              onChanged: (v) => setState(() => _isHidden = v),
            ),
          if (account != null) ...[
            const SizedBox(height: 16),
            if (locked)
              Text(tr(context, '거래가 있는 계좌는 삭제할 수 없습니다. 대신 숨기기를 쓰세요.'), style: note)
            else
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: Colors.red),
                  icon: const Icon(Icons.delete_outline),
                  label: Text(tr(context, '계좌 삭제')),
                  onPressed: _saving ? null : _delete,
                ),
              ),
          ],
        ],
      ),
    );
  }

  /// 결제일이 그달에 없으면(31일 등) 말일로 본다.
  String _dayLabel(BuildContext context, int day) => day == 31 ? tr(context, '말일') : tr(context, '%@일', [day]);

  /// 자동 기록을 켤 수 있나: 결제일·마감일·결제 계좌가 있고, 결제 계좌 통화가 카드와 같아야 한다.
  bool get _canAutoPay {
    if (_payDay == null || _closeDay == null || _paymentId == null) return false;
    final payment = ref.read(accountsProvider).value?.where((a) => a.id == _paymentId).firstOrNull;
    return payment != null && payment.currency == (widget.hasTransactions ? account!.currency : _currency);
  }

  /// 카드 결제일·이용 기간 마감일·결제일 자동 기록.
  List<Widget> _billingFields(BuildContext context, TextStyle? note) {
    DropdownButtonFormField<int?> dayField(String key, String label, int? value, ValueChanged<int?> onChanged) =>
        DropdownButtonFormField<int?>(
          key: Key(key),
          initialValue: value,
          isExpanded: true,
          decoration: InputDecoration(labelText: label),
          items: [
            DropdownMenuItem(value: null, child: Text(tr(context, '정하지 않음'))),
            for (var d = 1; d <= 31; d++) DropdownMenuItem(value: d, child: Text(_dayLabel(context, d))),
          ],
          onChanged: (v) => setState(() => onChanged(v)),
        );
    final billing = _payDay == null || _closeDay == null ? null : CardBilling(payDay: _payDay!, closeDay: _closeDay!);
    final next = billing?.nextStatement(LocalDay.today());
    return [
      Row(children: [
        Expanded(child: dayField('accountEditor.payDay', tr(context, '결제일'), _payDay, (v) => _payDay = v)),
        const SizedBox(width: 12),
        Expanded(child: dayField('accountEditor.closeDay', tr(context, '이용 기간 마감일'), _closeDay, (v) => _closeDay = v)),
      ]),
      const SizedBox(height: 6),
      Text(
        next == null
            ? tr(context, '카드 명세서의 결제일과 이용 기간 마지막 날을 넣으면 결제 예정액을 보여 줍니다.')
            : tr(context, '%@~%@ 사용분을 %@에 냅니다.',
                [dayTitle(context, next.from), dayTitle(context, next.to), dayTitle(context, next.payDate)]),
        key: const Key('accountEditor.billingExample'),
        style: note,
      ),
      SwitchListTile(
        key: const Key('accountEditor.autoPay'),
        contentPadding: EdgeInsets.zero,
        title: Text(tr(context, '결제일에 자동으로 기록')),
        subtitle: Text(tr(context, '켠 뒤 돌아오는 결제일부터, 그 기간 대금에서 선결제를 뺀 금액을 결제 계좌에서 카드로 이체한 것으로 기록합니다. 결제 계좌 통화가 카드와 같아야 합니다.')),
        value: _autoPay && _canAutoPay,
        onChanged: _canAutoPay ? (v) => setState(() => _autoPay = v) : null,
      ),
    ];
  }

  /// 카드 선결제 화면 열기.
  Widget _prepayTile(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        child: ListTile(
          key: const Key('accountEditor.prepay'),
          leading: const Icon(Icons.price_check),
          title: Text(tr(context, '선결제')),
          subtitle: Text(tr(context, '사용 내역을 골라 미리 갚은 것으로 기록')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            await CardPrepayPage.show(context, _live ?? account!);
            // 선결제 화면에서 결제 계좌를 바꿨으면 이 화면도 그 값으로(저장할 때 덮어쓰지 않게).
            if (mounted) setState(() => _paymentId = _live?.paymentAccountId);
          },
        ),
      );

  /// 지금 저장된 이 계좌(화면을 연 뒤 다른 곳에서 바뀐 값 포함).
  Account? get _live => ref.read(accountsProvider).value?.where((a) => a.id == account?.id).firstOrNull ?? account;

  /// 현재 잔액. 누르면 잔액 수정(차액을 지출·수입으로 기록할지 묻는다).
  Widget _balanceTile(BuildContext context) {
    final a = account!;
    final snap = ref.watch(snapshotProvider).value;
    final txns = ref.watch(allTransactionsProvider).value;
    final live = snap?.accountById[a.id] ?? a;
    final balance = snap != null && txns != null ? snap.balances(txns)[a.id] ?? live.openingBalance : null;
    _followOpening(live.openingBalance);
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        key: const Key('accountEditor.balance'),
        title: Text(tr(context, '현재 잔액')),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (balance != null)
            AmountText(Money(balance, live.currency),
                kind: balance < Decimal.zero ? TransactionKind.expense : null,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(width: 4),
          const Icon(Icons.chevron_right),
        ]),
        subtitle: Text(tr(context, '눌러서 잔액 수정')),
        onTap: balance == null ? null : () => BalanceAdjustPage.show(context, live, balance),
      ),
    );
  }

  /// 시작 잔액이 바깥에서 바뀌었고 사용자가 입력칸을 고치지 않았으면 새 값으로 바꾼다(저장 때 옛 값으로 덮지 않도록).
  void _followOpening(Decimal latest) {
    final seen = _openingSeen;
    if (seen == null || latest == seen) return;
    final untouched = AmountSeparators.of(context).parse(_opening.text) == seen;
    _openingSeen = latest;
    if (untouched) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _opening.text = AmountSeparators.of(context).format(latest));
      });
    }
  }

  static const _newGroup = 'new';
  int _pickerResets = 0;

  bool _inCustomGroup(List<AccountGroup> groups) => groups.any((g) => g.id == _groupId);

  String _groupValue(List<AccountGroup> groups) => _inCustomGroup(groups) ? 'group:$_groupId' : 'kind:${_kind.name}';

  Widget _choice(Widget icon, String label) =>
      Row(mainAxisSize: MainAxisSize.min, children: [icon, const SizedBox(width: 8), Flexible(child: Text(label, overflow: TextOverflow.ellipsis))]);

  Future<void> _pickGroup(String? value, List<AccountGroup> groups) async {
    if (value == null) return;
    if (value == _newGroup) {
      final name = await askGroupName(context, tr(context, '새 그룹 만들기'), '');
      if (name == null || !mounted) {
        setState(() => _pickerResets++); // 드롭다운을 원래 값으로 되돌린다
        return;
      }
      final id = await ref.read(repositoryProvider).saveGroup(name: name);
      if (mounted) setState(() => _groupId = id);
      return;
    }
    setState(() {
      if (value.startsWith('group:')) {
        _groupId = value.substring(6);
      } else {
        _groupId = null;
        _kind = AccountKind.fromName(value.substring(5));
      }
    });
  }

  Future<void> _save() async {
    final opening = AmountSeparators.of(context).parse(_opening.text);
    if (opening == null) return;
    setState(() => _saving = true);
    try {
      final repo = ref.read(repositoryProvider);
      final id = await repo.saveAccount(
            id: account?.id,
            name: _name.text.trim(),
            kind: _kind,
            currency: widget.hasTransactions ? account!.currency : _currency,
            // 체크카드는 자기 잔액이 없다(숨긴 시작 잔액 칸에 남은 값을 저장하지 않는다).
            openingBalance: _showsOpening ? opening : Decimal.zero,
            groupId: _inCustomGroup(ref.read(groupsProvider).value ?? const []) ? _groupId : null,
            isPrivate: _isPrivate,
            isHidden: _isHidden,
          );
      final payment = needsPaymentAccount(_kind) ? _paymentId : null;
      if (payment != (account == null ? null : _live?.paymentAccountId)) await repo.setPaymentAccount(id, payment);
      final card = canPrepay(_kind);
      final payDay = card ? _payDay : null, closeDay = card ? _closeDay : null, autoPay = card && _autoPay && _canAutoPay;
      final live = account == null ? null : _live;
      if (payDay != live?.payDay || closeDay != live?.closeDay || autoPay != (live?.autoPayAfter != null)) {
        await repo.setCardBilling(id, payDay: payDay, closeDay: closeDay, autoPay: autoPay);
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showMessage(context, '${tr(context, '저장하지 못했습니다')}: $e');
      }
    }
  }

  Future<void> _delete() async {
    final a = account!;
    final ok = await confirmDialog(
      context,
      title: tr(context, '계좌 삭제'),
      message: tr(context, '이 계좌를 쓰는 고정 지출도 함께 삭제됩니다.'),
      confirm: tr(context, '삭제'),
      destructive: true,
    );
    if (!ok || !mounted) return;
    final repo = ref.read(repositoryProvider);
    try {
      // 화면에서 본 뒤에 거래가 생겼을 수도 있으니 저장소가 다시 확인한다.
      if (await repo.accountHasTransactions(a.id)) {
        if (mounted) showMessage(context, tr(context, '거래가 있는 계좌는 삭제할 수 없습니다. 대신 숨기기를 쓰세요.'));
        return;
      }
      await repo.deleteAccount(a.id);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) showMessage(context, '$e');
    }
  }
}

/// 그룹 관리: 기본 그룹(계좌 종류)은 보여 주기만 하고, 직접 만든 그룹은 추가·이름 변경·삭제한다.
/// 직접 만든 그룹을 지우면 그 계좌들은 지워지지 않고 원래 종류의 기본 그룹으로 돌아간다.
class AccountGroupsPage extends ConsumerWidget {
  const AccountGroupsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = ref.watch(groupsProvider);
    final repo = ref.read(repositoryProvider);
    Future<void> add() async {
      final name = await askGroupName(context, tr(context, '그룹 추가'), '');
      if (name != null) await repo.saveGroup(name: name);
    }

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.close), tooltip: tr(context, '완료'), onPressed: () => Navigator.pop(context)),
        title: Text(tr(context, '그룹 관리')),
        actions: [IconButton(icon: const Icon(Icons.add), tooltip: tr(context, '그룹 추가'), onPressed: add)],
      ),
      body: asyncView(groups, (list) => ListView(children: [
            SectionHeader(tr(context, '내 그룹')),
            for (final g in list)
              ListTile(
                leading: const Icon(Icons.folder_outlined),
                title: Text(g.name),
                onTap: () async {
                  final name = await askGroupName(context, tr(context, '이름 변경'), g.name);
                  if (name != null) await repo.saveGroup(id: g.id, name: name);
                },
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: tr(context, '삭제'),
                  onPressed: () async {
                    final ok = await confirmDialog(
                      context,
                      title: tr(context, "'%@' 삭제", [g.name]),
                      message: tr(context, '그룹을 지워도 계좌는 지워지지 않고, 원래 종류의 기본 그룹으로 돌아갑니다.'),
                      confirm: tr(context, '삭제'),
                      destructive: true,
                    );
                    if (ok) await repo.deleteGroup(g.id);
                  },
                ),
              ),
            ListTile(
              leading: const Icon(Icons.add),
              title: Text(tr(context, '그룹 추가')),
              onTap: add,
            ),
            SectionFooter(tr(context, '계좌를 수정할 때 그룹을 고르면 자산 화면에서 그 그룹 아래에 모입니다.')),
            SectionHeader(tr(context, '기본 그룹')),
            for (final k in AccountKind.values)
              ListTile(
                dense: true,
                leading: Icon(accountKindIcon(k)),
                title: Text(accountKindTitle(context, k)),
                trailing: k.isLiability
                    ? Text(tr(context, '부채'), style: Theme.of(context).textTheme.labelSmall)
                    : null,
              ),
          ])),
    );
  }
}

/// 그룹 이름을 묻는다. 비우거나 취소하면 null.
Future<String?> askGroupName(BuildContext context, String title, String initial) async {
  final controller = TextEditingController(text: initial);
  final result = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: InputDecoration(labelText: tr(c, '그룹 이름')),
        onSubmitted: (v) => Navigator.pop(c, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: Text(tr(c, '취소'))),
        TextButton(onPressed: () => Navigator.pop(c, controller.text), child: Text(tr(c, '저장'))),
      ],
    ),
  );
  final name = result?.trim();
  return name == null || name.isEmpty ? null : name;
}

/// 오래 안 쓴 계좌 고르기. 잔액이 0인 것만 미리 고른다(저축·보험처럼 거래 없이 두는 계좌가 숨지 않게).
/// 고른 계좌 목록을 돌려준다.
class UnusedAccountsPage extends StatefulWidget {
  const UnusedAccountsPage({super.key, required this.unused});

  final List<UnusedAccount> unused;

  @override
  State<UnusedAccountsPage> createState() => _UnusedAccountsPageState();
}

class _UnusedAccountsPageState extends State<UnusedAccountsPage> {
  late final Set<String> _chosen = {for (final u in widget.unused) if (u.balance == Decimal.zero) u.account.id};

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(tr(context, '오래 안 쓴 자산')),
          actions: [
            TextButton(
              key: const Key('unused.hide'),
              onPressed: _chosen.isEmpty
                  ? null
                  : () => Navigator.pop(context, [for (final u in widget.unused) if (_chosen.contains(u.account.id)) u.account]),
              child: Text(tr(context, '숨기기')),
            ),
          ],
        ),
        body: CenteredListView(maxWidth: 640, bottom: 32, children: [
          SectionFooter(tr(context, '숨기기는 삭제와 다릅니다. 거래와 잔액은 그대로 남고 총자산에도 포함되며, 언제든 다시 보이게 할 수 있습니다.')),
          for (final u in widget.unused)
            CheckboxListTile(
              key: ValueKey('unused.${u.account.id}'),
              controlAffinity: ListTileControlAffinity.leading,
              value: _chosen.contains(u.account.id),
              onChanged: (v) => setState(() => v == true ? _chosen.add(u.account.id) : _chosen.remove(u.account.id)),
              title: Text(u.account.name, overflow: TextOverflow.ellipsis),
              subtitle: Text(u.lastUsed == null
                  ? tr(context, '거래 없음')
                  : tr(context, '마지막 거래 %@', [DateFormat.yMMMd(localeOf(context)).format(u.lastUsed!.startDate)])),
              secondary: AmountText(Money(u.balance, u.account.currency),
                  kind: u.balance < Decimal.zero ? TransactionKind.expense : null),
            ),
        ]),
      );
}
