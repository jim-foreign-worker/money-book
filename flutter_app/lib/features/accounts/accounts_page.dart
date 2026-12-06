import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/currency_code.dart';
import '../../core/decimal_text.dart';
import '../../core/ledger/statistics.dart';
import '../../core/local_day.dart';
import '../../core/money.dart';
import '../../core/records.dart';
import '../../data/ledger_snapshot.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../l10n/tr.dart';
import '../../ui/components.dart';
import 'balance_adjust.dart';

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

const double _editButtonWidth = 48;

class _AccountsPageState extends ConsumerState<AccountsPage> {
  bool _showHidden = true;
  bool _reordering = false;

  /// 순서 편집 중 화면에 바로 반영할 순서(저장이 스트림으로 돌아오기 전 깜빡임 방지).
  List<String>? _order;

  @override
  Widget build(BuildContext context) {
    final txns = ref.watch(allTransactionsProvider);
    final groups = ref.watch(groupsProvider).value ?? const <AccountGroup>[];
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, '자산')),
        actions: _reordering
            ? [TextButton(onPressed: () => setState(() => _reordering = false), child: Text(tr(context, '완료')))]
            : [
                IconButton(
                  icon: const Icon(Icons.add),
                  tooltip: tr(context, '계좌 추가'),
                  onPressed: () => _openEditor(null, hasTransactions: false),
                ),
                PopupMenuButton<String>(
                  onSelected: _onMenu,
                  itemBuilder: (c) => [
                    CheckedPopupMenuItem(value: 'hidden', checked: _showHidden, child: Text(tr(c, '숨긴 계좌 보기'))),
                    PopupMenuItem(value: 'reorder', child: Text(tr(c, '순서 편집'))),
                    PopupMenuItem(value: 'groups', child: Text(tr(c, '그룹 관리'))),
                  ],
                ),
              ],
      ),
      body: SnapshotBuilder(
        builder: (context, snap) => asyncView(txns, (all) {
          final balances = snap.balances(all);
          final used = <String>{for (final t in all) t.accountId, ...all.map((t) => t.counterAccountId).whereType<String>()};
          final content = _reordering
              ? _reorderList(snap, balances)
              : _list(context, snap, groups, balances, used);
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: content),
          );
        }),
      ),
    );
  }

  void _onMenu(String value) {
    switch (value) {
      case 'hidden':
        setState(() => _showHidden = !_showHidden);
      case 'reorder':
        setState(() {
          _reordering = true;
          _order = null;
        });
      case 'groups':
        showFormPage<void>(context, (_) => const AccountGroupsPage());
    }
  }

  Widget _list(BuildContext context, LedgerSnapshot snap, List<AccountGroup> groups, Map<String, Decimal> balances,
      Set<String> used) {
    final today = LocalDay.today();
    final base = snap.baseCurrency;
    NetWorth worthOf(Iterable<Account> list) => BalanceCalculator.netWorth(
          balances: balances,
          accounts: list.map((a) => a.record).toList(),
          baseCurrency: base,
          rates: snap.rateTable,
          on: today,
        );

    // 총자산은 숨긴 계좌도 포함한다(Swift 와 같음). 숨긴 계좌는 흐리게 보이거나 메뉴로 감출 수 있다.
    final worth = worthOf(snap.accounts);
    final liabilities = snap.accounts.where((a) => a.kind.isLiability).toList();
    final visible = snap.accounts.where((a) => _showHidden || !a.isHidden).toList();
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
                inCustomGroup: sectionOf(account, groups) is CustomSection),
        ],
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
        // 계좌 줄의 금액과 오른쪽 끝을 맞춘다(계좌 줄은 금액 뒤에 수정 버튼 48).
        Padding(
          padding: const EdgeInsets.only(right: _editButtonWidth),
          child: AmountText(Money(subtotal.total, subtotal.baseCurrency),
              kind: subtotal.total < Decimal.zero ? TransactionKind.expense : null,
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        ),
      ]),
    );
  }

  Widget _row(BuildContext context, LedgerSnapshot snap, Account account, Decimal balance, Set<String> used,
      {required bool inCustomGroup}) {
    final theme = Theme.of(context);
    final hasTransactions = used.contains(account.id);
    final subtitle = <String>[
      account.currency.code,
      if (inCustomGroup) accountKindTitle(context, account.kind),
      if (account.isHidden) tr(context, '숨김'),
    ].join(' · ');
    void menu(Offset position) => _showRowMenu(position, account, balance, hasTransactions);
    return Opacity(
      opacity: account.isHidden ? 0.5 : 1,
      child: GestureDetector(
        onSecondaryTapDown: (d) => menu(d.globalPosition),
        onLongPressStart: (d) => menu(d.globalPosition),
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
          subtitle: Text(subtitle),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            AmountText(Money(balance, account.currency),
                kind: balance < Decimal.zero ? TransactionKind.expense : null,
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600, letterSpacing: 0)),
            IconButton(
              constraints: const BoxConstraints.tightFor(width: _editButtonWidth, height: _editButtonWidth),
              color: theme.colorScheme.outline,
              icon: const Icon(Icons.edit_square, size: 20),
              tooltip: tr(context, '잔액 수정'),
              onPressed: () => BalanceAdjustPage.show(context, account, balance),
            ),
          ]),
          onTap: () => _openEditor(account, hasTransactions: hasTransactions),
        ),
      ),
    );
  }

  Future<void> _showRowMenu(Offset position, Account account, Decimal balance, bool hasTransactions) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(position & const Size(1, 1), Offset.zero & overlay.size),
      items: [
        PopupMenuItem(value: 'adjust', child: ListTile(leading: const Icon(Icons.edit_square), title: Text(tr(context, '잔액 수정')))),
        PopupMenuItem(value: 'edit', child: ListTile(leading: const Icon(Icons.edit_outlined), title: Text(tr(context, '계좌 수정')))),
      ],
    );
    if (!mounted) return;
    if (choice == 'adjust') await BalanceAdjustPage.show(context, account, balance);
    if (choice == 'edit') await _openEditor(account, hasTransactions: hasTransactions);
  }

  Future<void> _openEditor(Account? account, {required bool hasTransactions}) {
    final base = ref.read(householdProvider).value?.baseCurrency ?? CurrencyCode.krw;
    return showFormPage<void>(
      context,
      (_) => AccountEditorPage(account: account, defaultCurrency: base, hasTransactions: hasTransactions),
    );
  }

  /// 순서 편집: 모든 계좌(숨긴 계좌 포함)를 한 줄로 놓고 끌어서 옮긴다.
  Widget _reorderList(LedgerSnapshot snap, Map<String, Decimal> balances) {
    final byId = snap.accountById;
    final ids = (_order ?? snap.accounts.map((a) => a.id).toList()).where(byId.containsKey).toList();
    for (final a in snap.accounts) {
      if (!ids.contains(a.id)) ids.add(a.id);
    }
    return Column(children: [
      SectionFooter(tr(context, '끌어서 순서를 바꾸세요.')),
      Expanded(
        child: ReorderableListView(
          buildDefaultDragHandles: false,
          onReorderItem: (from, to) {
            final next = [...ids];
            next.insert(to, next.removeAt(from));
            setState(() => _order = next);
            ref.read(repositoryProvider).reorderAccounts(next);
          },
          children: [
            for (var i = 0; i < ids.length; i++)
              ListTile(
                key: ValueKey(ids[i]),
                leading: Icon(accountKindIcon(byId[ids[i]]!.kind)),
                title: Text(byId[ids[i]]!.name),
                subtitle: Text(accountKindTitle(context, byId[ids[i]]!.kind)),
                trailing: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle)),
              ),
          ],
        ),
      ),
    ]);
  }
}

/// 계좌 추가·수정. Swift AccountEditorView 대응 + 그룹·개인 계좌.
class AccountEditorPage extends ConsumerStatefulWidget {
  const AccountEditorPage({super.key, required this.account, required this.defaultCurrency, required this.hasTransactions});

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
  bool _saving = false;

  Account? get account => widget.account;

  @override
  void initState() {
    super.initState();
    final a = account;
    _name = TextEditingController(text: a?.name ?? '');
    _opening = TextEditingController(text: a == null ? '0' : DecimalText.encode(a.openingBalance));
    _currency = a?.currency ?? widget.defaultCurrency;
    _kind = a?.kind ?? AccountKind.bank;
    _isHidden = a?.isHidden ?? false;
    _isPrivate = a?.isPrivate ?? false;
    _groupId = a?.groupId;
  }

  @override
  void dispose() {
    _name.dispose();
    _opening.dispose();
    super.dispose();
  }

  bool get _valid => _name.text.trim().isNotEmpty && DecimalText.parseAmount(_opening.text) != null;

  @override
  Widget build(BuildContext context) {
    final groups = ref.watch(groupsProvider).value ?? const <AccountGroup>[];
    final locked = widget.hasTransactions;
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
          gap,
          TextField(
            key: const Key('accountEditor.opening'),
            controller: _opening,
            keyboardType: const TextInputType.numberWithOptions(signed: true, decimal: true),
            decoration: InputDecoration(labelText: tr(context, '시작 잔액'), suffixText: _currency.code),
            onChanged: (_) => setState(() {}),
          ),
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
    final opening = DecimalText.parseAmount(_opening.text);
    if (opening == null) return;
    setState(() => _saving = true);
    try {
      await ref.read(repositoryProvider).saveAccount(
            id: account?.id,
            name: _name.text.trim(),
            kind: _kind,
            currency: widget.hasTransactions ? account!.currency : _currency,
            openingBalance: opening,
            groupId: _inCustomGroup(ref.read(groupsProvider).value ?? const []) ? _groupId : null,
            isPrivate: _isPrivate,
            isHidden: _isHidden,
          );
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
