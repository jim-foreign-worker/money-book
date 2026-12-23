import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/currency_code.dart';
import '../../core/local_day.dart';
import '../../core/money.dart';
import '../../core/records.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../l10n/tr.dart';
import '../../ui/components.dart';
import '../../ui/amount_input.dart';
import 'balance_adjust.dart' show showFormPage;

/// 선결제를 쓸 수 있는 계좌(신용카드).
bool canPrepay(AccountKind kind) => kind == AccountKind.creditCard;

/// 연결 계좌가 꼭 있어야 하는 카드: 신용카드(결제일에 빠짐), 체크카드(쓰는 즉시 빠짐).
bool needsPaymentAccount(AccountKind kind) => kind == AccountKind.creditCard || kind == AccountKind.checkCard;

/// [kind] 카드로 쓰는 데 필요한 연결이 다 있나. 체크카드는 통화가 같은 연결 계좌, 신용카드는 결제 계좌·결제일·마감일.
/// 연결 계좌가 [accounts] 에 없으면(배우자의 개인 계좌처럼 안 보이는 계좌) 이미 정해 둔 것으로 본다.
bool cardLinkReady(
  AccountKind kind, {
  required String? paymentId,
  required CurrencyCode currency,
  required int? payDay,
  required int? closeDay,
  required Iterable<Account> accounts,
}) {
  if (!needsPaymentAccount(kind)) return true;
  if (paymentId == null) return false;
  if (kind == AccountKind.creditCard) return payDay != null && closeDay != null;
  final bank = accounts.where((a) => a.id == paymentId).firstOrNull;
  return bank == null || bank.currency == currency;
}

/// 카드 결제 계좌로 고를 수 있는 계좌: 카드·대출이 아닌, 숨기지 않은 다른 계좌(마이너스 통장은 된다).
/// 보기만 하는 계좌(자녀의 개인 계좌)는 뺀다.
List<Account> paymentAccountChoices(List<Account> accounts, String? cardId, String userId) => accounts
    .where((a) => a.id != cardId && !a.isHidden && !a.kind.isCard && a.kind != AccountKind.loan && a.canEdit(userId))
    .toList();

/// 선결제 목록에 처음부터 보여 주는 기간(일). 그 앞의 안 갚은 내역은 '이전 내역 보기'로 연다.
const prepayRecentDays = 62;

/// 카드 선결제: 아직 갚지 않은 카드 사용 내역을 골라(또는 금액만 넣어) 결제 계좌 → 카드 이체로 기록한다.
/// 고른 내역은 "갚음"으로 표시되고, 그 이체를 지우면 다시 안 갚은 내역이 된다. 실제 돈은 옮기지 않는다.
class CardPrepayPage extends ConsumerStatefulWidget {
  const CardPrepayPage({super.key, required this.card});

  final Account card;

  static Future<void> show(BuildContext context, Account card) => showFormPage<void>(context, (_) => CardPrepayPage(card: card));

  @override
  ConsumerState<CardPrepayPage> createState() => _CardPrepayPageState();
}

class _CardPrepayPageState extends ConsumerState<CardPrepayPage> {
  final _amount = TextEditingController();
  final _paid = TextEditingController();
  final _picked = <String>{};
  bool _amountTouched = false;
  LocalDay _day = LocalDay.today();
  String? _paymentId;
  bool _saving = false;

  /// 목록은 화면을 여는 동안 한 번만 구독한다(긴 목록이 다시 그려질 때 다시 구독하지 않게).
  List<Txn>? _charges;
  List<(Txn, int)> _payments = const [];
  int _olderCount = 0;
  bool _showOlder = false;
  final _subs = <StreamSubscription<void>>[];
  StreamSubscription<void>? _chargeSub;

  Account get card => widget.card;

  /// 최근 [prepayRecentDays]일부터. 평소 결제일에 이미 나간 오래된 내역이 다 "안 갚음"으로 쌓여 보이지 않게.
  final int _fromDay = LocalDay.today().addingDays(-prepayRecentDays).dayNumber;

  @override
  void initState() {
    super.initState();
    final repo = ref.read(repositoryProvider);
    _listenCharges();
    _subs
      ..add(repo.watchCardPrepayments(card.id).listen((rows) {
        if (mounted) setState(() => _payments = rows);
      }))
      ..add(repo.watchOlderUnsettledCount(card.id, _fromDay).listen((n) {
        if (mounted) setState(() => _olderCount = n);
      }));
    _paymentId = card.paymentAccountId;
  }

  void _listenCharges() {
    _chargeSub?.cancel();
    _chargeSub = ref
        .read(repositoryProvider)
        .watchUnsettledCardCharges(card.id, fromDay: _showOlder ? null : _fromDay)
        .listen((rows) {
      if (!mounted) return;
      setState(() {
        _charges = rows;
        _picked.removeWhere((id) => !rows.any((t) => t.id == id)); // 다른 기기에서 갚았거나 지운 내역
        _followTotal(rows);
      });
    });
  }

  @override
  void dispose() {
    _chargeSub?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _amount.dispose();
    _paid.dispose();
    super.dispose();
  }

  /// 고른 내역의 합계(지출 +, 환불·캐시백 −).
  Decimal _total(List<Txn> charges) => charges
      .where((t) => _picked.contains(t.id))
      .fold(Decimal.zero, (sum, t) => t.kind == TransactionKind.income ? sum - t.amount : sum + t.amount);

  void _toggle(String id, bool on, List<Txn> charges) {
    setState(() {
      on ? _picked.add(id) : _picked.remove(id);
      _followTotal(charges);
    });
  }

  /// 금액을 직접 고치지 않았으면 고른 합계를 따라간다.
  void _followTotal(List<Txn> charges) {
    if (_amountTouched) return;
    final total = _total(charges);
    _amount.text = total > Decimal.zero ? AmountSeparators.of(context).format(total) : '';
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsProvider).value ?? const <Account>[];
    final choices = paymentAccountChoices(accounts, card.id, ref.watch(repositoryProvider).userId);
    final payment = choices.where((a) => a.id == _paymentId).firstOrNull;
    final otherCurrency = payment != null && payment.currency != card.currency;
    final amount = AmountSeparators.of(context).parse(_amount.text);
    final paid = AmountSeparators.of(context).parse(_paid.text);
    final ready = payment != null &&
        amount != null &&
        amount > Decimal.zero &&
        (!otherCurrency || (paid != null && paid > Decimal.zero)) &&
        !_saving;
    final theme = Theme.of(context);
    final note = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.close), tooltip: tr(context, '닫기'), onPressed: () => Navigator.pop(context)),
        title: Text(tr(context, '%@ 선결제', [card.name])),
      ),
      body: Builder(
        builder: (context) {
          final charges = _charges;
          if (charges == null) return const Center(child: CircularProgressIndicator());
          final total = _total(charges);
          final allPicked = charges.isNotEmpty && charges.every((t) => _picked.contains(t.id));
          return ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: DropdownButtonFormField<String>(
                  key: ValueKey('cardPrepay.payment.${payment?.id}'),
                  initialValue: payment?.id,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: tr(context, '결제 계좌')),
                  hint: Text(tr(context, '대금이 빠져나가는 계좌를 고르세요')),
                  items: [
                    for (final a in choices) DropdownMenuItem(value: a.id, child: Text('${a.name} · ${a.currency.code}', overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: _pickPayment,
                ),
              ),
              if (choices.isEmpty)
                SectionFooter(tr(context, '결제 계좌로 쓸 은행·현금 계좌를 먼저 추가하세요.')),
              SectionHeader(tr(context, '아직 갚지 않은 내역')),
              if (!_showOlder && _olderCount > 0)
                ListTile(
                  key: const Key('cardPrepay.older'),
                  title: Text(tr(context, '최근 %lld일 내역만 보여 줍니다.', [prepayRecentDays]), style: note),
                  trailing: TextButton(
                    onPressed: () {
                      setState(() => _showOlder = true);
                      _listenCharges();
                    },
                    child: Text(tr(context, '이전 내역 %lld건 보기', [_olderCount])),
                  ),
                ),
              if (charges.isEmpty)
                ListTile(title: Text(tr(context, '갚을 내역이 없습니다.'), style: note))
              else ...[
                CheckboxListTile(
                  key: const Key('cardPrepay.all'),
                  value: allPicked,
                  title: Text(tr(context, '전체 선택')),
                  secondary: AmountText(Money(total, card.currency), style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                  controlAffinity: ListTileControlAffinity.leading,
                  onChanged: (on) => setState(() {
                    on == true ? _picked.addAll(charges.map((t) => t.id)) : _picked.clear();
                    _followTotal(charges);
                  }),
                ),
                const Divider(height: 1),
                for (final t in charges)
                  CheckboxListTile(
                    key: Key('cardPrepay.charge.${t.id}'),
                    value: _picked.contains(t.id),
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(t.content.isEmpty ? tr(context, '(내용 없음)') : t.content, overflow: TextOverflow.ellipsis),
                    subtitle: Text(dayTitle(context, t.day)),
                    secondary: AmountText(
                      Money(t.kind == TransactionKind.income ? -t.amount : t.amount, card.currency),
                      kind: t.kind == TransactionKind.income ? TransactionKind.income : null,
                    ),
                    onChanged: (on) => _toggle(t.id, on == true, charges),
                  ),
              ],
              SectionHeader(tr(context, '갚을 금액')),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  key: const Key('cardPrepay.amount'),
                  controller: _amount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [AmountInputFormatter(AmountSeparators.of(context))],
                  decoration: InputDecoration(labelText: tr(context, '카드에 갚는 금액'), suffixText: card.currency.code),
                  onChanged: (_) => setState(() => _amountTouched = _amount.text.isNotEmpty),
                ),
              ),
              if (otherCurrency)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: TextField(
                    key: const Key('cardPrepay.paid'),
                    controller: _paid,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [AmountInputFormatter(AmountSeparators.of(context))],
                    decoration: InputDecoration(labelText: tr(context, '결제 계좌에서 빠진 금액'), suffixText: payment.currency.code),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ListTile(
                title: Text(tr(context, '날짜')),
                trailing: Text(DateFormat.yMMMd(localeOf(context)).format(_day.startDate), style: theme.textTheme.bodyLarge),
                onTap: _pickDay,
              ),
              SectionFooter(tr(context,
                  '내역을 고르지 않고 금액만 갚아도 됩니다. 고른 내역은 금액과 상관없이 "갚음"으로 표시됩니다. 앱에 기록만 하며, 실제 결제는 카드사·은행 앱에서 하세요.')),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: FilledButton(
                  key: const Key('cardPrepay.save'),
                  onPressed: ready ? () => _save(charges, amount, otherCurrency ? paid : null) : null,
                  child: Text(tr(context, '선결제 기록')),
                ),
              ),
              _paymentsSection(context, accounts),
            ],
          );
        },
      ),
    );
  }

  Widget _paymentsSection(BuildContext context, List<Account> accounts) => Builder(
        builder: (context) {
          final rows = _payments;
          if (rows.isEmpty) return const SizedBox.shrink();
          final names = {for (final a in accounts) a.id: a.name};
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SectionHeader(tr(context, '최근 카드 결제')),
            for (final (t, count) in rows)
              ListTile(
                key: Key('cardPrepay.payment.${t.id}'),
                title: AmountText(Money(t.incomingAmount ?? t.amount, card.currency)),
                subtitle: Text([
                  dayTitle(context, t.day),
                  names[t.accountId] ?? tr(context, '알 수 없는 계좌'),
                  if (count > 0) tr(context, '내역 %lld건', [count]),
                ].join(' · ')),
                // 갚음으로 표시한 내역이 있는 선결제만 여기서 취소한다. 평소 대금 이체 같은 다른 이체는 거래 목록에서 고친다.
                trailing: count > 0
                    ? IconButton(
                        icon: const Icon(Icons.undo),
                        tooltip: tr(context, '선결제 취소'),
                        onPressed: () => _cancel(t, count),
                      )
                    : null,
              ),
            SectionFooter(tr(context, '내역을 골라 갚은 선결제는 취소할 수 있습니다. 취소하면 그 결제 기록을 지우고, 갚음으로 표시한 내역은 다시 갚지 않은 내역이 됩니다. 다른 이체는 거래 목록에서 고치거나 지우세요.')),
          ]);
        },
      );

  Future<void> _pickPayment(String? id) async {
    if (id == null) return;
    setState(() => _paymentId = id);
    try {
      await ref.read(repositoryProvider).setPaymentAccount(card.id, id); // 다음에도 이 계좌로
    } catch (e) {
      if (mounted) showMessage(context, '${tr(context, '저장하지 못했습니다')}: $e');
    }
  }

  Future<void> _pickDay() async {
    final picked = await showDatePicker(context: context, initialDate: _day.startDate, firstDate: DateTime(1990), lastDate: DateTime(2100));
    if (picked != null) setState(() => _day = LocalDay.fromDateTime(picked));
  }

  Future<void> _save(List<Txn> charges, Decimal amount, Decimal? paid) async {
    final picked = charges.where((t) => _picked.contains(t.id)).map((t) => t.id).toList();
    setState(() => _saving = true);
    try {
      await ref.read(repositoryProvider).prepayCard(
            cardId: card.id,
            paymentAccountId: _paymentId!,
            day: _day,
            cardAmount: amount,
            paidAmount: paid,
            chargeIds: picked,
            content: tr(context, '카드 선결제'),
          );
      if (!mounted) return;
      setState(() {
        _saving = false;
        _picked.clear();
        _amountTouched = false;
        _amount.clear();
        _paid.clear();
      });
      showMessage(context, tr(context, '%@ 선결제를 기록했습니다.', [formatMoney(context, Money(amount, card.currency))]));
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showMessage(context, '${tr(context, '저장하지 못했습니다')}: $e');
      }
    }
  }

  Future<void> _cancel(Txn payment, int count) async {
    final ok = await confirmDialog(
      context,
      title: tr(context, '선결제 취소'),
      message: tr(context, '이 결제 기록을 지우고 내역 %lld건을 다시 갚지 않은 내역으로 돌립니다.', [count]),
      confirm: tr(context, '선결제 취소'),
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await ref.read(repositoryProvider).deleteTransactions([payment.id]);
    } catch (e) {
      if (mounted) showMessage(context, '$e');
    }
  }
}

/// 카드 편집 화면의 결제 계좌 고르기(없음 포함).
class PaymentAccountField extends ConsumerWidget {
  const PaymentAccountField({super.key, required this.cardId, required this.value, required this.onChanged, this.currency, this.label});

  final String? cardId;
  final String? value;
  final ValueChanged<String?> onChanged;

  /// 주면 이 통화의 계좌만 고를 수 있다.
  final CurrencyCode? currency;
  final String? label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final choices =
        paymentAccountChoices(ref.watch(accountsProvider).value ?? const <Account>[], cardId, ref.watch(repositoryProvider).userId)
            .where((a) => currency == null || a.currency == currency)
            .toList();
    final current = choices.any((a) => a.id == value) ? value : null;
    return DropdownButtonFormField<String?>(
      key: ValueKey('accountEditor.payment.$current'),
      initialValue: current,
      isExpanded: true,
      decoration: InputDecoration(labelText: label ?? tr(context, '결제 계좌')),
      items: [
        DropdownMenuItem<String?>(value: null, child: Text(tr(context, '정하지 않음'))),
        for (final a in choices) DropdownMenuItem<String?>(value: a.id, child: Text('${a.name} · ${a.currency.code}', overflow: TextOverflow.ellipsis)),
      ],
      onChanged: onChanged,
    );
  }
}

