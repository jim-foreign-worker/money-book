import 'package:material_ui/material_ui.dart' hide YearPicker;
import 'package:material_ui/material_ui.dart' as m show YearPicker;

import '../core/local_day.dart';
import '../l10n/tr.dart';

/// 날짜 고르기: 달력에서 날짜를 누르면 확인 단추 없이 바로 정해진다. 연필을 누르면 숫자로 넣는다.
Future<LocalDay?> pickDay(BuildContext context, LocalDay initial, {int firstYear = 1970}) async {
  final first = DateTime(firstYear), last = DateTime(2100);
  final start = initial.startDate.isBefore(first) ? first : (initial.startDate.isAfter(last) ? last : initial.startDate);
  final picked = await showDialog<Object>(context: context, builder: (_) => _DayDialog(initial: start, first: first, last: last));
  if (picked is DateTime) return LocalDay.fromDateTime(picked);
  if (picked != _typeIn || !context.mounted) return null;
  final typed = await showDatePicker(
      context: context, initialDate: start, firstDate: first, lastDate: last, initialEntryMode: DatePickerEntryMode.inputOnly);
  return typed == null ? null : LocalDay.fromDateTime(typed);
}

const _typeIn = 'type';

class _DayDialog extends StatefulWidget {
  const _DayDialog({required this.initial, required this.first, required this.last});

  final DateTime initial, first, last;

  @override
  State<_DayDialog> createState() => _DayDialogState();
}

class _DayDialogState extends State<_DayDialog> {
  final _calendar = GlobalKey();

  /// 연도 목록이 떠 있는가. 달력 위젯은 연도를 골라도 날짜가 바뀌었다고 알리므로, 그때는 닫지 않는다.
  bool get _choosingYear {
    var found = false;
    void visit(Element e) {
      if (found) return;
      if (e.widget is m.YearPicker) {
        found = true;
      } else {
        e.visitChildren(visit);
      }
    }

    (_calendar.currentContext as Element?)?.visitChildren(visit);
    return found;
  }

  @override
  Widget build(BuildContext context) {
    final words = MaterialLocalizations.of(context), theme = Theme.of(context);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(24, 12, 12, 0),
              child: Row(children: [
                Expanded(child: Text(words.formatMediumDate(widget.initial), style: theme.textTheme.titleLarge)),
                IconButton(
                  tooltip: words.inputDateModeButtonLabel,
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => Navigator.pop(context, _typeIn),
                ),
              ]),
            ),
            CalendarDatePicker(
              key: _calendar,
              initialDate: widget.initial,
              firstDate: widget.first,
              lastDate: widget.last,
              onDateChanged: (d) {
                if (!_choosingYear) Navigator.pop(context, d);
              },
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: TextButton(onPressed: () => Navigator.pop(context), child: Text(tr(context, '취소'))),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
