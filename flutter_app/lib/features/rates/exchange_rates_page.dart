import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/currency_code.dart';
import '../../core/decimal_text.dart';
import '../../core/local_day.dart';
import '../../core/money.dart';
import '../../core/rates/exchange_rate_provider.dart';
import '../../core/rates/exchange_rate_table.dart';
import '../../data/ledger_snapshot.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../l10n/tr.dart';
import '../../services/rate_sync.dart';
import '../../ui/components.dart';
import '../../ui/amount_input.dart';

/// home_shell 과 같은 키(하루 한 번 자동 갱신한 날의 day_number).
const _lastSyncKey = 'lastRateSyncDay';

/// 환율 화면: 오늘 적용 환율, 자동 갱신, 수동 입력(ECB가 고시하지 않는 VND 등). Swift ExchangeRatesView 대응.
class ExchangeRatesPage extends ConsumerStatefulWidget {
  const ExchangeRatesPage({super.key});

  /// 1 VND = 0.05 KRW처럼 반올림하면 0이 되는 환율은 10배씩 키운 단위(1,000 VND = ₩51)로 보여 준다.
  static int displayUnit(Decimal rate) {
    var unit = 1;
    while (rate * Decimal.fromInt(unit) < Decimal.fromInt(10) && unit < 1000000) {
      unit *= 10;
    }
    return unit;
  }

  @override
  ConsumerState<ExchangeRatesPage> createState() => _ExchangeRatesPageState();
}

class _ExchangeRatesPageState extends ConsumerState<ExchangeRatesPage> {
  bool _syncing = false;
  String? _message;
  int? _lastSyncDay;

  @override
  void initState() {
    super.initState();
    _loadLastSync();
  }

  Future<void> _loadLastSync() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) setState(() => _lastSyncDay = prefs.getInt(_lastSyncKey));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(tr(context, '환율')),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: tr(context, '지금 갱신'),
              onPressed: _syncing ? null : _sync,
            ),
          ],
        ),
        body: SnapshotBuilder(
          builder: (context, snap) => Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: _body(context, snap)),
          ),
        ),
      );

  Widget _body(BuildContext context, LedgerSnapshot snap) {
    final base = snap.baseCurrency;
    final today = LocalDay.today();
    final currencies = snap.accounts.map((a) => a.currency).where((c) => c != base).toSet().toList()..sort();
    final manual = (ref.watch(ratesProvider).value ?? const <RateRow>[]).where((r) => r.isManual).toList();
    final theme = Theme.of(context);
    final secondary = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline);

    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
      SectionHeader(tr(context, '오늘 적용 환율 → %@', [base.code])),
      for (final currency in currencies) _rateRow(context, snap, currency, base, today, secondary),
      if (currencies.isEmpty)
        ListTile(title: Text(tr(context, '기준 통화(%@)와 다른 통화의 계좌가 없습니다.', [base.code]), style: secondary)),
      SectionFooter(tr(context, '출처: %1\$@, ECB가 고시하지 않는 통화(VND 등)는 %2\$@. 주말·공휴일은 직전 고시일 환율을 씁니다.',
          [FrankfurterProvider().name, CurrencyAPIProvider().name])),
      const Divider(height: 24),
      ListTile(
        key: const Key('rates.syncNow'),
        leading: const Icon(Icons.refresh),
        title: Text(tr(context, '지금 갱신')),
        trailing: _syncing ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : null,
        enabled: !_syncing,
        onTap: _sync,
      ),
      if (_message != null) Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: Text(_message!, style: secondary)),
      if (_lastSyncDay != null)
        ListTile(
          title: Text(tr(context, '마지막 자동 갱신')),
          trailing: Text(LocalDay.fromDayNumber(_lastSyncDay!).iso, style: theme.textTheme.bodyMedium),
        ),
      SectionHeader(tr(context, '직접 입력한 환율')),
      for (final rate in manual)
        ListTile(
          title: Text('${rate.day.iso} · 1 ${rate.base.code}'),
          subtitle: rate.source == 'manual' ? null : Text(rate.source),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Text('${DecimalText.encode(rate.rate)} ${rate.quote.code}',
                style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: tr(context, '삭제'),
              onPressed: () => ref.read(repositoryProvider).deleteManualRate(rate.id),
            ),
          ]),
        ),
      ListTile(
        key: const Key('rates.addManual'),
        leading: const Icon(Icons.add),
        title: Text(tr(context, '환율 직접 입력')),
        onTap: () => _openManualEditor(base),
      ),
    ]);
  }

  Widget _rateRow(BuildContext context, LedgerSnapshot snap, CurrencyCode currency, CurrencyCode base, LocalDay today,
      TextStyle? secondary) {
    final applied = snap.rateTable.rate(from: currency, to: base, on: today);
    final unit = applied == null ? 1 : ExchangeRatesPage.displayUnit(applied.rate);
    final unitText = NumberFormat.decimalPattern(localeOf(context)).format(unit);
    return ListTile(
      title: Text('$unitText ${currency.code}'),
      trailing: applied == null
          ? Text(tr(context, '환율 없음'), style: const TextStyle(color: Colors.orange))
          : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(formatMoney(context, Money(applied.rate * Decimal.fromInt(unit), base)),
                  style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
              Text(_detail(context, applied), style: secondary),
            ]),
    );
  }

  String _detail(BuildContext context, AppliedRate applied) {
    final parts = <String>[
      if (applied.publishedDay != null) tr(context, '%@ 고시', [applied.publishedDay!.iso]),
      if (applied.isManual) tr(context, '직접 입력'),
      if (applied.isCross) tr(context, '교차(%@)', [applied.path.map((c) => c.code).join('→')]),
    ];
    return parts.join(' · ');
  }

  Future<void> _sync() async {
    if (_syncing) return;
    setState(() {
      _syncing = true;
      _message = null;
    });
    final repo = ref.read(repositoryProvider);
    String text;
    try {
      final result = await syncRates(repo);
      final prefs = await SharedPreferences.getInstance();
      final today = LocalDay.today().dayNumber;
      await prefs.setInt(_lastSyncKey, today);
      _lastSyncDay = today;
      if (!mounted) return;
      text = tr(context, '새 환율 %lld건을 받았습니다.', [result.inserted]);
      if (result.unsupported.isNotEmpty) {
        text += ' ${tr(context, '%@는 출처가 고시하지 않아 직접 입력해야 합니다.', [result.unsupported.map((c) => c.code).join(', ')])}';
      }
    } catch (e) {
      if (!mounted) return;
      text = tr(context, '갱신하지 못했습니다: %@', ['$e']);
    }
    setState(() {
      _syncing = false;
      _message = text;
    });
  }

  Future<void> _openManualEditor(CurrencyCode base) {
    Widget builder(BuildContext _) => ManualRateEditor(defaultQuote: base);
    if (MediaQuery.sizeOf(context).width >= 720) {
      return showDialog<void>(
        context: context,
        builder: (c) => Dialog(
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 460, maxHeight: 560), child: builder(c)),
        ),
      );
    }
    return Navigator.of(context).push<void>(MaterialPageRoute(fullscreenDialog: true, builder: builder));
  }
}

/// 환율 직접 입력. 같은 날·통화쌍은 덮어쓴다.
class ManualRateEditor extends ConsumerStatefulWidget {
  const ManualRateEditor({super.key, required this.defaultQuote});

  final CurrencyCode defaultQuote;

  @override
  ConsumerState<ManualRateEditor> createState() => _ManualRateEditorState();
}

class _ManualRateEditorState extends ConsumerState<ManualRateEditor> {
  final _rate = TextEditingController();
  LocalDay _day = LocalDay.today();
  CurrencyCode _base = CurrencyCode.vnd;
  late CurrencyCode _quote = widget.defaultQuote;
  bool _saving = false;

  Decimal? get _value {
    final v = AmountSeparators.of(context).parse(_rate.text);
    return v != null && v > Decimal.zero ? v : null;
  }

  @override
  void dispose() {
    _rate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canSave = _value != null && _base != _quote && !_saving;
    const gap = SizedBox(height: 12);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.close), tooltip: tr(context, '취소'), onPressed: () => Navigator.pop(context)),
        title: Text(tr(context, '환율 직접 입력')),
        actions: [TextButton(onPressed: canSave ? _save : null, child: Text(tr(context, '저장')))],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr(context, '고시일')),
          trailing: Text(DateFormat.yMMMd(localeOf(context)).format(_day.startDate)),
          onTap: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: _day.startDate,
              firstDate: DateTime(1990),
              lastDate: DateTime(2100),
            );
            if (picked != null) setState(() => _day = LocalDay.fromDateTime(picked));
          },
        ),
        gap,
        CurrencyField(label: tr(context, '1 단위 통화'), value: _base, onChanged: (c) => setState(() => _base = c)),
        gap,
        CurrencyField(label: tr(context, '환산 통화'), value: _quote, onChanged: (c) => setState(() => _quote = c)),
        gap,
        TextField(
          key: const Key('manualRate.rate'),
          controller: _rate,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [AmountInputFormatter(AmountSeparators.of(context))],
          decoration: InputDecoration(labelText: tr(context, '환율 (1 %@ = ? %@)', [_base.code, _quote.code])),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        Text(
          tr(context, '같은 날짜에는 직접 입력한 환율이 자동 환율보다 우선합니다. 이후 날짜는 새 고시가 나올 때까지 이 값을 씁니다(최대 14일).'),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.outline),
        ),
      ]),
    );
  }

  Future<void> _save() async {
    final rate = _value;
    if (rate == null) return;
    setState(() => _saving = true);
    try {
      await ref.read(repositoryProvider).setManualRate(day: _day, base: _base, quote: _quote, rate: rate);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showMessage(context, '${tr(context, '저장하지 못했습니다')}: $e');
      }
    }
  }
}
