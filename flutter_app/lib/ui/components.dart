import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;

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

/// 월 이동 막대(< 2026년 12월 > [이번 달]).
/// 넓은 화면(Mac·Windows·태블릿)은 오른쪽에 '이번 달' 버튼을 두고, 왼쪽에 같은 폭의 빈칸을 두어 제목이 가운데에 머문다.
/// 좁은 화면은 자리가 없어 버튼 대신 제목을 누르면 이번 달로 간다(넓은 화면도 같다).
class MonthPicker extends StatelessWidget {
  const MonthPicker({super.key, required this.month, required this.onChanged});

  final YearMonth month;
  final ValueChanged<YearMonth> onChanged;

  @override
  Widget build(BuildContext context) {
    final current = LocalDay.today().yearMonth;
    return _PeriodPicker(
      title: monthTitle(context, month),
      todayLabel: tr(context, '이번 달'),
      isCurrent: month == current,
      onPrevious: () => onChanged(month.previous),
      onNext: () => onChanged(month.next),
      onToday: () => onChanged(current),
      todayKey: const Key('picker.thisMonth'),
    );
  }
}

/// 연도 선택(< 2026 > [올해]).
class YearPicker extends StatelessWidget {
  const YearPicker({super.key, required this.year, required this.onChanged});

  final int year;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final current = LocalDay.today().yearMonth.year;
    return _PeriodPicker(
      title: DateFormat.y(localeOf(context)).format(DateTime(year)),
      todayLabel: tr(context, '올해'),
      isCurrent: year == current,
      onPrevious: () => onChanged(year - 1),
      onNext: () => onChanged(year + 1),
      onToday: () => onChanged(current),
      todayKey: const Key('picker.thisYear'),
    );
  }
}

class _PeriodPicker extends StatelessWidget {
  const _PeriodPicker({
    required this.title,
    required this.todayLabel,
    required this.isCurrent,
    required this.onPrevious,
    required this.onNext,
    required this.onToday,
    required this.todayKey,
  });

  final String title;
  final String todayLabel;
  final bool isCurrent;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onToday;
  final Key todayKey;

  static const _todayWidth = 76.0;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 600;
    final today = SizedBox(
      width: _todayWidth,
      child: TextButton(
        key: todayKey,
        style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8), visualDensity: VisualDensity.compact),
        // 이미 이번 달이면 눌러도 변화가 없으니 흐리게 둔다(자리는 그대로라 제목이 움직이지 않는다).
        onPressed: isCurrent ? null : onToday,
        // 긴 언어(This month, Bulan ini 등)는 잘리지 않게 글자를 줄인다.
        child: FittedBox(fit: BoxFit.scaleDown, child: Text(todayLabel, maxLines: 1)),
      ),
    );
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (wide) const SizedBox(width: _todayWidth),
      IconButton(tooltip: tr(context, '이전 달'), icon: const Icon(Icons.chevron_left), onPressed: onPrevious),
      // 큰 글씨에서는 제목을 자리에 맞춰 줄인다(옆 단추가 화면 밖으로 밀리지 않게).
      Flexible(
        child: Tooltip(
          message: isCurrent ? '' : todayLabel,
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: isCurrent ? null : onToday,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 110),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(title, maxLines: 1, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
                ),
              ),
            ),
          ),
        ),
      ),
      IconButton(tooltip: tr(context, '다음 달'), icon: const Icon(Icons.chevron_right), onPressed: onNext),
      if (wide) today,
    ]);
  }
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
        if (destructive)
          DestructiveButton(onPressed: () => Navigator.pop(c, true), label: confirm)
        else
          TextButton(onPressed: () => Navigator.pop(c, true), child: Text(confirm)),
      ],
    ),
  );
  return result ?? false;
}

/// 지우기처럼 되돌리기 어려운 동작의 버튼. 빨간 바탕에 흰 글자로 한눈에 위험한 버튼임을 알린다.
class DestructiveButton extends StatelessWidget {
  const DestructiveButton({super.key, required this.onPressed, required this.label});

  final VoidCallback? onPressed;
  final String label;

  @override
  Widget build(BuildContext context) => FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700, foregroundColor: Colors.white),
        child: Text(label),
      );
}

/// 짧은 안내(스낵바).
void showMessage(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// 지운 뒤 잠깐(4초) 되돌릴 수 있는 안내. 되돌리기를 누르면 [onUndo], 누르지 않고 사라지면 [onCommit].
/// 다른 안내가 이 안내를 밀어내도 [onCommit] 이 불린다(지우기를 이어서 해도 앞의 것이 확정된다).
/// 앱을 떠날 때도 바로 확정한다: 안내가 떠 있는 동안 앱이 종료되면 지운 것이 되살아나기 때문이다.
/// [above] 는 화면 아래 입력줄처럼 가리지 말아야 할 것의 높이다(그만큼 위에 띄운다).
/// [onCommit] 은 화면이 닫힌 뒤에도 불릴 수 있으니 BuildContext·ref 를 쓰지 말고 미리 잡아 둔 값만 쓴다.
void showUndoMessage(BuildContext context, String text,
    {required VoidCallback onUndo, required FutureOr<void> Function() onCommit, double above = 0}) {
  final messenger = ScaffoldMessenger.of(context);
  late final AppLifecycleListener lifecycle;
  var done = false;
  // 확정과 되돌리기 중 먼저 온 것 하나만 한다.
  bool finish() {
    if (done) return false;
    done = true;
    lifecycle.dispose();
    return true;
  }

  Future<void> commit() async {
    if (finish()) await onCommit();
  }

  // 이 안내가 떠 있는 동안에만 듣는다. 확정했으면 되돌리기 버튼도 함께 치운다.
  Future<void> leave() {
    final saved = commit();
    if (messenger.mounted) messenger.removeCurrentSnackBar();
    return saved;
  }

  // 휴대폰은 앱 전환 화면(inactive)에서 바로 종료할 수 있다. PC 는 창을 옮겨 다니기만 해도 inactive 라 숨기거나 끝낼 때만 본다.
  final phone = defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.android;
  lifecycle = AppLifecycleListener(
    onInactive: phone ? () => unawaited(leave()) : null,
    onHide: () => unawaited(leave()),
    onExitRequested: () async {
      await leave();
      return AppExitResponse.exit;
    },
  );
  messenger.hideCurrentSnackBar();
  messenger
      .showSnackBar(SnackBar(
        content: Text(text),
        duration: const Duration(seconds: 4),
        // 되돌리기 버튼이 있는 안내는 기본으로 계속 떠 있다. 시간이 지나면 사라지고 지우기가 확정돼야 한다.
        persist: false,
        behavior: above > 0 ? SnackBarBehavior.floating : null,
        margin: above > 0 ? EdgeInsets.fromLTRB(12, 0, 12, above + 8) : null,
        action: SnackBarAction(
          label: tr(context, '되돌리기'),
          onPressed: () {
            if (finish()) onUndo();
          },
        ),
      ))
      .closed
      .then((_) {
    unawaited(commit());
  });
}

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

/// 넓은 화면(iPad·Mac)에서 목록 내용을 가운데 [maxWidth] 폭으로 모은다. 좁으면 그대로 꽉 채운다.
/// 좌우를 여백으로 비우는 방식이라 스크롤은 화면 끝에서도 된다.
class CenteredListView extends StatelessWidget {
  const CenteredListView({super.key, required this.maxWidth, required this.children, this.bottom = 0});

  final double maxWidth;
  final double bottom;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
        final side = math.max(0.0, (constraints.maxWidth - maxWidth) / 2);
        return ListView(padding: EdgeInsets.fromLTRB(side, 0, side, bottom), children: children);
      });
}

/// 영수증 + 카메라 아이콘. Material 에는 둘을 합친 아이콘이 없어서 영수증 오른쪽 아래에
/// 카메라 배지를 얹는다. 배지 뒤에 바탕색 원을 깔아 영수증 선과 겹쳐 보이지 않게 한다.
class ReceiptCameraIcon extends StatelessWidget {
  const ReceiptCameraIcon({super.key});

  @override
  Widget build(BuildContext context) {
    final iconTheme = IconTheme.of(context);
    final size = iconTheme.size ?? 24;
    final badge = size * 0.58;
    // 앱바 위에서 쓰므로 앱바 바탕색으로 배지 테두리를 판다.
    final bg = Theme.of(context).appBarTheme.backgroundColor ?? Theme.of(context).colorScheme.surface;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(clipBehavior: Clip.none, children: [
        Icon(Icons.receipt_long_outlined, size: size),
        Positioned(
          right: -size * 0.14,
          bottom: -size * 0.12,
          child: Container(
            padding: EdgeInsets.all(size * 0.05),
            decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
            child: Icon(Icons.photo_camera, size: badge),
          ),
        ),
      ]),
    );
  }
}
