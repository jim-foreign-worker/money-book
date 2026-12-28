import 'dart:math' as math;

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:material_ui/material_ui.dart' hide YearPicker;

import '../../core/currency_code.dart';
import '../../core/ledger/statistics.dart';
import '../../core/local_day.dart';
import '../../core/money.dart';
import '../../core/records.dart';
import '../../data/ledger_snapshot.dart';
import '../../data/providers.dart';
import '../../l10n/tr.dart';
import '../../ui/components.dart';

enum StatsPeriod { month, year }

/// 통계·리포트(F25): 월간 / 연간. 모든 거래를 기준 통화로, 각 거래일의 환율로 환산해 합산한다.
/// Swift StatisticsView 대응. 그래프는 패키지 없이 CustomPaint 로 그린다.
class StatisticsPage extends ConsumerStatefulWidget {
  const StatisticsPage({super.key, this.today});

  /// 테스트용 '오늘'.
  final LocalDay? today;

  @override
  ConsumerState<StatisticsPage> createState() => _StatisticsPageState();
}

class _StatisticsPageState extends ConsumerState<StatisticsPage> {
  StatsPeriod _period = StatsPeriod.month;
  late YearMonth _month;
  late int _year;
  TransactionKind _kind = TransactionKind.expense;

  LocalDay get _today => widget.today ?? LocalDay.today();

  @override
  void initState() {
    super.initState();
    _month = _today.yearMonth;
    _year = _today.year;
  }

  /// 올해는 지난 달 수(이번 달 포함), 지난 해는 12.
  int get _monthsElapsed {
    final today = _today;
    if (_year < today.year) return 12;
    if (_year > today.year) return 1;
    return today.month;
  }

  @override
  Widget build(BuildContext context) {
    final txns = ref.watch(allTransactionsProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, '통계')),
        actions: [
          // AppBar 의 actions 는 폭 제한이 없다: 큰 글씨에서 다음 달 단추가 화면 밖으로 밀리지 않게 막대의 폭을 정한다.
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.7),
            child: _period == StatsPeriod.month
                ? MonthPicker(month: _month, onChanged: (m) => setState(() => _month = m))
                : YearPicker(year: _year, onChanged: (y) => setState(() => _year = y)),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SnapshotBuilder(builder: (context, snap) => asyncView(txns, (all) => _body(context, snap, snap.records(all)))),
    );
  }

  Widget _body(BuildContext context, LedgerSnapshot snap, List<TransactionRecord> records) {
    final calculator = snap.calculator;
    final range = _period == StatsPeriod.month
        ? DayRange.month(_month)
        : DayRange(YearMonth(_year, 1).firstDay, YearMonth(_year, 12).lastDay);
    final summary = calculator.summarize(records, range);
    final months = _period == StatsPeriod.month
        ? [for (var offset = 5; offset >= 0; offset--) _monthsBefore(_month, offset)]
        : [for (var m = 1; m <= 12; m++) YearMonth(_year, m)];
    final trend = calculator.trend(records, months);
    final categories = summary.categories.where((c) => c.kind == _kind).toList();
    final base = summary.baseCurrency;

    final summaryPart = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: SegmentedButton<StatsPeriod>(
          segments: [
            ButtonSegment(value: StatsPeriod.month, label: Text(tr(context, '월간'))),
            ButtonSegment(value: StatsPeriod.year, label: Text(tr(context, '연간'))),
          ],
          selected: {_period},
          onSelectionChanged: (s) => setState(() => _period = s.first),
        ),
      ),
      _line(context, tr(context, '수입'), AmountText(Money(summary.income, base), kind: TransactionKind.income)),
      _line(context, tr(context, '지출'), AmountText(Money(summary.expense, base), kind: TransactionKind.expense)),
      _line(context, tr(context, '합계'), AmountText(Money(summary.net, base))),
      if (_period == StatsPeriod.year) ..._yearlyLines(context, summary, base),
      SectionFooter(tr(context, '기준 통화 %@ · 거래마다 그날의 환율로 환산 · 이체 제외', [base.code])),
      if (summary.missingRates.isNotEmpty) ...[
        SectionHeader(tr(context, '환율이 없어 빠진 거래')),
        for (final missing in summary.missingRates)
          ListTile(dense: true, title: Text('${missing.day.iso} · ${missing.currency.code}')),
        SectionFooter(tr(context, '환율 화면에서 갱신하거나 직접 입력하세요.')),
      ],
    ];

    final categoryPart = <Widget>[
      SectionHeader(tr(context, '분류별')),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: SegmentedButton<TransactionKind>(
          segments: [
            ButtonSegment(value: TransactionKind.expense, label: Text(tr(context, '지출'))),
            ButtonSegment(value: TransactionKind.income, label: Text(tr(context, '수입'))),
          ],
          selected: {_kind},
          onSelectionChanged: (s) => setState(() => _kind = s.first),
        ),
      ),
      if (categories.isEmpty)
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(tr(context, '이 기간 %@ 내역이 없습니다.', [tr(context, _kind.title)]),
              style: TextStyle(color: Theme.of(context).colorScheme.outline)),
        )
      else ...[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: SizedBox(
            height: 220,
            child: CustomPaint(
              key: const Key('statistics.donut'),
              painter: _DonutPainter(
                values: [for (final c in categories) c.amount.toDouble()],
                colors: [for (var i = 0; i < categories.length; i++) _palette(i)],
                background: Theme.of(context).colorScheme.surfaceContainerHighest,
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ),
        for (var i = 0; i < categories.length; i++) _categoryRow(context, categories[i], _palette(i), base),
      ],
    ];

    final trendPart = <Widget>[
      SectionHeader(_period == StatsPeriod.month ? tr(context, '최근 6개월') : tr(context, '월별')),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          _legend(context, Colors.red.withValues(alpha: 0.7), tr(context, '지출')),
          const SizedBox(width: 16),
          _legend(context, Colors.blue.withValues(alpha: 0.7), tr(context, '수입')),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
        child: SizedBox(
          height: 220,
          child: CustomPaint(
            key: const Key('statistics.trend'),
            painter: _TrendPainter(
              points: trend,
              labels: [for (final p in trend) monthShort(context, p.month)],
              labelStyle: Theme.of(context).textTheme.labelSmall!.copyWith(color: Theme.of(context).colorScheme.outline),
              axisColor: Theme.of(context).colorScheme.outlineVariant,
              formatAxis: (v) => NumberFormat.compact(locale: localeOf(context)).format(v),
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
      if (_period == StatsPeriod.year)
        for (final point in trend.reversed)
          ListTile(
            dense: true,
            title: Text(DateFormat.MMMM(localeOf(context)).format(point.month.firstDay.startDate)),
            trailing: _fit(context, Row(mainAxisSize: MainAxisSize.min, children: [
              AmountText(Money(point.income, base), kind: TransactionKind.income, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(width: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 110),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: AmountText(Money(point.expense, base), kind: TransactionKind.expense),
                ),
              ),
            ])),
          ),
    ];

    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth >= 720) {
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [...summaryPart, ...trendPart])),
          const VerticalDivider(width: 1),
          Expanded(child: ListView(padding: const EdgeInsets.only(bottom: 24), children: categoryPart)),
        ]);
      }
      return ListView(padding: const EdgeInsets.only(bottom: 24), children: [...summaryPart, ...categoryPart, ...trendPart]);
    });
  }

  static YearMonth _monthsBefore(YearMonth month, int count) {
    var m = month;
    for (var i = 0; i < count; i++) {
      m = m.previous;
    }
    return m;
  }

  List<Widget> _yearlyLines(BuildContext context, PeriodSummary summary, CurrencyCode base) {
    final counted = Decimal.fromInt(_monthsElapsed);
    Decimal divide(Decimal v) => (v / counted).toDecimal(scaleOnInfinitePrecision: 10);
    return [
      _line(context, tr(context, '월평균 지출'), AmountText(Money(divide(summary.expense), base), kind: TransactionKind.expense)),
      _line(context, tr(context, '월평균 수입'), AmountText(Money(divide(summary.income), base), kind: TransactionKind.income)),
      if (summary.income > Decimal.zero)
        _line(
          context,
          tr(context, '저축률'),
          Text(_percent(context, (summary.net / summary.income).toDouble())),
        ),
    ];
  }

  Widget _line(BuildContext context, String label, Widget value) => ListTile(dense: true, title: Text(label), trailing: _fit(context, value));

  /// 큰 글씨의 긴 금액이 줄을 다 차지해 이름이 사라지지 않게, 줄의 60%를 넘으면 줄여서 보여 준다.
  Widget _fit(BuildContext context, Widget value) => ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.6),
        child: FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerEnd, child: value),
      );

  Widget _categoryRow(BuildContext context, CategoryTotal item, Color color, CurrencyCode base) {
    final name = item.name == '미분류' ? tr(context, '미분류') : item.name;
    return ListTile(
      dense: true,
      leading: Container(width: 12, height: 12, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
      minLeadingWidth: 12,
      title: Text(name),
      trailing: _fit(context, Row(mainAxisSize: MainAxisSize.min, children: [
        Text(_percent(context, item.share),
            style: TextStyle(
                color: Theme.of(context).colorScheme.outline, fontFeatures: const [FontFeature.tabularFigures()])),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 110),
          child: Align(alignment: Alignment.centerRight, child: AmountText(Money(item.amount, base))),
        ),
      ])),
    );
  }

  Widget _legend(BuildContext context, Color color, String label) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 10, height: 10, color: color),
        const SizedBox(width: 6),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ]);

  static String _percent(BuildContext context, double value) =>
      NumberFormat.decimalPercentPattern(locale: localeOf(context), decimalDigits: 1).format(value);

  static const _colors = [
    Color(0xFF4E79A7), Color(0xFFF28E2B), Color(0xFFE15759), Color(0xFF76B7B2), Color(0xFF59A14F),
    Color(0xFFEDC948), Color(0xFFB07AA1), Color(0xFFFF9DA7), Color(0xFF9C755F), Color(0xFFBAB0AC),
  ];

  static Color _palette(int i) => _colors[i % _colors.length];
}

/// 도넛 그래프(분류별 비율).
class _DonutPainter extends CustomPainter {
  _DonutPainter({required this.values, required this.colors, required this.background});

  final List<double> values;
  final List<Color> colors;
  final Color background;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = math.min(size.width, size.height) / 2;
    final stroke = radius * 0.4;
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: radius - stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    final total = values.fold(0.0, (a, b) => a + b);
    if (total <= 0) {
      canvas.drawArc(rect, 0, math.pi * 2, false, paint..color = background);
      return;
    }
    var start = -math.pi / 2;
    for (var i = 0; i < values.length; i++) {
      final sweep = values[i] / total * math.pi * 2;
      canvas.drawArc(rect, start, sweep, false, paint..color = colors[i]);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) => old.values != values || old.colors != colors || old.background != background;
}

/// 월별 막대(지출 빨강·수입 파랑 나란히).
class _TrendPainter extends CustomPainter {
  _TrendPainter({
    required this.points,
    required this.labels,
    required this.labelStyle,
    required this.axisColor,
    required this.formatAxis,
  });

  final List<MonthTrend> points;
  final List<String> labels;
  final TextStyle labelStyle;
  final Color axisColor;
  final String Function(double) formatAxis;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    final maxValue = points.fold(0.0, (m, p) => math.max(m, math.max(p.income.toDouble(), p.expense.toDouble())));
    final top = maxValue <= 0 ? 1.0 : maxValue;

    TextPainter text(String s) =>
        TextPainter(text: TextSpan(text: s, style: labelStyle), textDirection: TextDirection.ltr)..layout();

    final axisLabels = [for (final f in [0.0, 0.5, 1.0]) (f, text(formatAxis(top * f)))];
    final left = axisLabels.map((l) => l.$2.width).reduce(math.max) + 6;
    final bottomLabelHeight = text('0').height + 4;
    final chart = Rect.fromLTRB(left, 4, size.width, size.height - bottomLabelHeight);

    final axis = Paint()
      ..color = axisColor
      ..strokeWidth = 1;
    for (final (f, painter) in axisLabels) {
      final y = chart.bottom - chart.height * f;
      canvas.drawLine(Offset(chart.left, y), Offset(chart.right, y), axis);
      painter.paint(canvas, Offset(left - 6 - painter.width, y - painter.height / 2));
    }

    final slot = chart.width / points.length;
    final barWidth = math.min(18.0, slot * 0.35);
    final expensePaint = Paint()..color = Colors.red.withValues(alpha: 0.7);
    final incomePaint = Paint()..color = Colors.blue.withValues(alpha: 0.7);
    for (var i = 0; i < points.length; i++) {
      final center = chart.left + slot * i + slot / 2;
      final expenseHeight = chart.height * (points[i].expense.toDouble() / top);
      final incomeHeight = chart.height * (points[i].income.toDouble() / top);
      canvas.drawRect(Rect.fromLTWH(center - barWidth - 1, chart.bottom - expenseHeight, barWidth, expenseHeight), expensePaint);
      canvas.drawRect(Rect.fromLTWH(center + 1, chart.bottom - incomeHeight, barWidth, incomeHeight), incomePaint);
      if (i < labels.length) {
        final label = text(labels[i]);
        if (label.width <= slot || i.isEven || points.length <= 6) {
          label.paint(canvas, Offset(center - label.width / 2, chart.bottom + 4));
        }
      }
    }
  }

  @override
  bool shouldRepaint(_TrendPainter old) => old.points != points || old.labels != labels || old.labelStyle != labelStyle;
}
