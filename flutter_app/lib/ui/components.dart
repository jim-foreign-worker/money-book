import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../core/currency_code.dart';
import '../core/local_day.dart';
import '../core/money.dart';
import '../core/records.dart';
import '../data/ledger_snapshot.dart';
import '../l10n/tr.dart';

// 여러 화면이 같이 쓰는 위젯·형식화. Swift Components.swift 대응.

String localeOf(BuildContext context) => Localizations.localeOf(context).toLanguageTag();

/// 금액 문자열. 반올림은 표시할 때만(KRW 0자리, USD 2자리).
String formatMoney(BuildContext context, Money money) => money.format(localeOf(context));

/// 수입 파랑·지출 빨강(국내 가계부 관례).
Color? kindColor(TransactionKind? kind) => switch (kind) {
      TransactionKind.income => Colors.blue,
      TransactionKind.expense => Colors.red,
      _ => null,
    };

/// 금액 표시. 수입은 파란색, 지출은 빨간색.
class AmountText extends StatelessWidget {
  const AmountText(this.money, {super.key, this.kind, this.style});

  final Money money;
  final TransactionKind? kind;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final base = style ?? DefaultTextStyle.of(context).style;
    return Text(
      formatMoney(context, money),
      style: base.copyWith(color: kindColor(kind) ?? base.color, fontFeatures: const [FontFeature.tabularFigures()]),
    );
  }
}

/// "12월 5일 (금)" — 목록 머리글.
String dayTitle(BuildContext context, LocalDay day) => DateFormat.MMMEd(localeOf(context)).format(day.startDate);

/// "2026년 12월".
String monthTitle(BuildContext context, YearMonth month) => DateFormat.yMMMM(localeOf(context)).format(month.firstDay.startDate);

/// "12월".
String monthShort(BuildContext context, YearMonth month) => DateFormat.MMM(localeOf(context)).format(month.firstDay.startDate);

/// 월 이동 막대(< 2026년 12월 >).
class MonthPicker extends StatelessWidget {
  const MonthPicker({super.key, required this.month, required this.onChanged});

  final YearMonth month;
  final ValueChanged<YearMonth> onChanged;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(icon: const Icon(Icons.chevron_left), onPressed: () => onChanged(month.previous)),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 110),
          child: Text(monthTitle(context, month), textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
        ),
        IconButton(icon: const Icon(Icons.chevron_right), onPressed: () => onChanged(month.next)),
      ]);
}

/// 연도 선택(< 2026 >).
class YearPicker extends StatelessWidget {
  const YearPicker({super.key, required this.year, required this.onChanged});

  final int year;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(icon: const Icon(Icons.chevron_left), onPressed: () => onChanged(year - 1)),
        Text(DateFormat.y(localeOf(context)).format(DateTime(year)), style: Theme.of(context).textTheme.titleMedium),
        IconButton(icon: const Icon(Icons.chevron_right), onPressed: () => onChanged(year + 1)),
      ]);
}

/// 통화 이름(기기 언어). intl 에 이름이 없으면 코드만.
String currencyName(BuildContext context, CurrencyCode code) {
  try {
    final name = NumberFormat.simpleCurrency(locale: localeOf(context), name: code.code).currencyName;
    return name == null || name == code.code ? code.code : '${code.code} · $name';
  } catch (_) {
    return code.code;
  }
}

/// 통화 선택(드롭다운). 목록에 없는 통화가 선택돼 있으면 맨 앞에 넣는다.
class CurrencyField extends StatelessWidget {
  const CurrencyField({super.key, required this.label, required this.value, required this.onChanged, this.enabled = true});

  final String label;
  final CurrencyCode value;
  final ValueChanged<CurrencyCode> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final options = CurrencyCode.common.contains(value) ? CurrencyCode.common : [value, ...CurrencyCode.common];
    return DropdownButtonFormField<CurrencyCode>(
      initialValue: value,
      decoration: InputDecoration(labelText: label),
      items: [for (final c in options) DropdownMenuItem(value: c, child: Text(c.code))],
      onChanged: enabled ? (c) => c == null ? null : onChanged(c) : null,
    );
  }
}

/// 스냅샷(계좌·분류·환율)이 준비되면 그리기. 로딩·오류는 공통 처리.
class SnapshotBuilder extends ConsumerWidget {
  const SnapshotBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, LedgerSnapshot snap) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref.watch(snapshotProvider).when(
        data: (snap) => builder(context, snap),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
      );
}

/// AsyncValue 를 그리는 짧은 도우미.
Widget asyncView<T>(AsyncValue<T> value, Widget Function(T data) builder) => value.when(
      data: builder,
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('$e')),
    );

/// 확인 대화상자. true = 확인.
Future<bool> confirmDialog(BuildContext context, {required String title, String? message, required String confirm, bool destructive = false}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: message == null ? null : Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr(c, '취소'))),
        TextButton(
          onPressed: () => Navigator.pop(c, true),
          style: destructive ? TextButton.styleFrom(foregroundColor: Colors.red) : null,
          child: Text(confirm),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// 짧은 안내(스낵바).
void showMessage(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// 섹션 머리글(설정·목록용).
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
        child: Row(children: [
          Expanded(child: Text(title, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.primary))),
          ?trailing,
        ]),
      );
}

/// 섹션 아래 설명.
class SectionFooter extends StatelessWidget {
  const SectionFooter(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Text(text, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.outline)),
      );
}
