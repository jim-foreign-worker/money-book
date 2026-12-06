import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/money.dart';
import '../../core/spreadsheet/import_parser.dart';
import '../../core/spreadsheet/xlsx.dart';
import '../../data/providers.dart';
import '../../l10n/tr.dart';
import '../../services/spreadsheet_service.dart';
import '../../ui/components.dart';
import 'spreadsheet_l10n.dart';

/// 업로드 미리보기(F23): 머리글 행·열 매핑을 확인·수정하고, 오류·중복·새 계좌를 본 뒤 저장한다.
/// Swift ImportPreviewView 이식. 연도가 뒤에 오는 날짜(03/04/2024)가 있으면 일/월 순서도 고른다.
class ImportPreviewPage extends ConsumerStatefulWidget {
  const ImportPreviewPage({super.key, required this.pending});

  final PendingImport pending;

  @override
  ConsumerState<ImportPreviewPage> createState() => _ImportPreviewPageState();
}

class _ImportPreviewPageState extends ConsumerState<ImportPreviewPage> {
  late int _headerRow;
  late ColumnMapping _mapping;
  late ImportContext _context;
  late ImportPreview _preview;
  bool _includeDuplicates = false;
  bool _showOnlyProblems = false;
  bool _saving = false;

  List<List<String>> get _table => widget.pending.table;

  @override
  void initState() {
    super.initState();
    _context = widget.pending.context.copy();
    _headerRow = ImportParser.detectHeaderRow(_table);
    _mapping = ColumnMapping.detect(_header(_headerRow));
    _recompute();
    _applySaved(_headerRow);
  }

  /// 같은 머리글에 쓴 매핑·날짜 순서가 있으면 불러온다.
  Future<void> _applySaved(int row) async {
    final saved = await SavedMappings.load(_header(row));
    if (!mounted || row != _headerRow || saved == null) return;
    setState(() {
      _mapping = saved.mapping;
      if (saved.dateOrder != null) _context.ambiguousDateOrder = saved.dateOrder!;
      _recompute();
    });
  }

  List<String> _header(int row) => row >= 0 && row < _table.length ? _table[row] : const [];

  void _recompute() {
    _preview = ImportParser.preview(table: _table, headerRow: _headerRow, mapping: _mapping, context: _context);
  }

  void _update(VoidCallback change) => setState(() {
        change();
        _recompute();
      });

  int get _importCount => _mapping.missingRequired.isEmpty
      ? _preview.importable.where((r) => _includeDuplicates || !r.isDuplicate).length
      : 0;

  @override
  Widget build(BuildContext context) {
    final missing = _mapping.missingRequired;
    final importCount = _importCount;
    final rows = _showOnlyProblems ? _preview.rows.where((r) => r.issues.isNotEmpty).toList() : _preview.rows;
    final shown = missing.isEmpty ? rows.take(500).toList() : const <ImportedRow>[];

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.close), tooltip: tr(context, '취소'), onPressed: () => Navigator.pop(context)),
        title: Text(widget.pending.fileName, overflow: TextOverflow.ellipsis),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(
              onPressed: importCount == 0 || _saving ? null : _commit,
              child: Text(tr(context, '%lld건 가져오기', [importCount])),
            ),
          ),
        ],
        bottom: _saving ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2)) : null,
      ),
      body: constrainedBody(CustomScrollView(slivers: [
        SliverList.list(children: [
          ..._mappingSection(missing),
          ..._summarySection(importCount),
          if (_preview.newAccounts.isNotEmpty && missing.isEmpty) ...[
            SectionHeader(tr(context, '새로 만들 계좌')),
            for (final account in _preview.newAccounts)
              ListTile(dense: true, title: Text(account.name), trailing: Text(account.currency.code)),
          ],
          if (missing.isEmpty) SectionHeader(tr(context, '행')),
        ]),
        SliverList.builder(itemCount: shown.length, itemBuilder: (context, i) => _rowTile(shown[i])),
        SliverList.list(children: [
          if (missing.isEmpty && rows.length > 500)
            ListTile(title: Text(tr(context, '… 외 %lld행', [rows.length - 500]), style: TextStyle(color: Theme.of(context).colorScheme.outline))),
          const SizedBox(height: 32),
        ]),
      ])),
    );
  }

  // ───────── 열 매핑 ─────────

  List<Widget> _mappingSection(List<ImportField> missing) {
    final columns = _columnIndices;
    final outline = Theme.of(context).colorScheme.outline;
    return [
      SectionHeader(tr(context, '열 매핑')),
      _padded(DropdownButtonFormField<int>(
        key: ValueKey('header-$_headerRow'),
        initialValue: _headerRow,
        isExpanded: true,
        decoration: InputDecoration(labelText: tr(context, '머리글 행')),
        items: [
          for (var i = 0; i < _table.length && i < 20; i++)
            DropdownMenuItem(value: i, child: Text(tr(context, '%lld행: %@', [i + 1, _rowSummary(_table[i])]), overflow: TextOverflow.ellipsis)),
        ],
        onChanged: (row) {
          if (row == null || row == _headerRow) return;
          _update(() {
            _headerRow = row;
            _mapping = ColumnMapping.detect(_header(row));
          });
          _applySaved(row);
        },
      )),
      for (final field in ImportField.mappingOrder)
        _padded(DropdownButtonFormField<int?>(
          key: ValueKey('${field.name}-$_headerRow-${_mapping.columns[field]}'),
          initialValue: _mapping.columns[field],
          isExpanded: true,
          decoration: InputDecoration(
            labelText: fieldTitle(context, field),
            helperText: _note(field),
          ),
          items: [
            DropdownMenuItem<int?>(value: null, child: Text(tr(context, '사용 안 함'), style: TextStyle(color: outline))),
            for (final column in columns)
              DropdownMenuItem<int?>(value: column, child: Text(_columnLabel(column), overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (column) => _update(() => _mapping.assign(field, column)),
        )),
      if (_hasAmbiguousDates) _dateOrderPicker(),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: TextButton(
            onPressed: () => _update(() => _mapping = ColumnMapping.detect(_header(_headerRow))),
            child: Text(tr(context, '자동 인식으로 되돌리기')),
          ),
        ),
      ),
      if (missing.isEmpty)
        SectionFooter(_mapping.usesSplitAmount
            ? tr(context, '출금 열에 값이 있으면 지출, 입금 열에 값이 있으면 수입으로 읽습니다(구분 열이 있으면 구분이 우선). 한 열은 한 항목에만 지정되고, 가져오면 이 매핑을 기억합니다.')
            : tr(context, '한 열은 한 항목에만 지정됩니다. 가져오면 이 매핑을 기억했다가 같은 머리글의 파일에 다시 씁니다. 구분 열이 없으면 금액 부호로 판단합니다(음수 = 지출). 은행 내역처럼 출금·입금 열이 나뉘어 있으면 금액 대신 출금·입금을 지정하세요.'))
      else
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Text(
            tr(context, '필수 항목을 지정하세요: %@', [
              missing.map((f) => f == ImportField.amount ? tr(context, '금액(또는 출금·입금)') : fieldTitle(context, f)).join(', '),
            ]),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.red),
          ),
        ),
    ];
  }

  Widget _padded(Widget child) => Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 4), child: child);

  String? _note(ImportField field) => switch (field) {
        ImportField.date || ImportField.account => tr(context, '필수'),
        ImportField.amount => tr(context, '필수 · 또는 출금/입금'),
        ImportField.withdrawal || ImportField.deposit => tr(context, '금액 대신'),
        _ => null,
      };

  List<int> get _columnIndices {
    var width = 0;
    for (final row in _table.skip(_headerRow).take(50)) {
      if (row.length > width) width = row.length;
    }
    return List.generate(width, (i) => i);
  }

  /// "B · 거래일자 (예: 2024-01-02)"
  String _columnLabel(int column) {
    final header = _header(_headerRow);
    final title = column < header.length ? header[column] : '';
    String? sample;
    for (final row in _table.skip(_headerRow + 1)) {
      if (column < row.length && row[column].trim().isNotEmpty) {
        sample = row[column];
        break;
      }
    }
    var label = '${XLSXColumn.letters(column)} · ${title.isEmpty ? tr(context, '(머리글 없음)') : title}';
    if (sample != null) label += ' ${tr(context, '(예: %@)', [sample.length > 20 ? sample.substring(0, 20) : sample])}';
    return label;
  }

  String _rowSummary(List<String> row) {
    final text = row.where((c) => c.isNotEmpty).take(4).join(' | ');
    if (text.isEmpty) return tr(context, '(빈 행)');
    return text.length > 60 ? text.substring(0, 60) : text;
  }

  // ───────── 날짜 순서 ─────────

  static final _ambiguousDate = RegExp(r'^\s*(\d{1,2})\D+(\d{1,2})\D+\d{4}');

  /// 날짜 열에 일·월이 둘 다 12 이하라 순서가 갈리는 값(03/04/2024)이 있는지.
  bool get _hasAmbiguousDates {
    final column = _mapping.columns[ImportField.date];
    if (column == null) return false;
    for (final row in _table.skip(_headerRow + 1)) {
      if (column >= row.length) continue;
      final m = _ambiguousDate.firstMatch(row[column]);
      if (m == null) continue;
      final a = int.parse(m.group(1)!), b = int.parse(m.group(2)!);
      if (a <= 12 && b <= 12 && a != b) return true;
    }
    return false;
  }

  Widget _dateOrderPicker() => _padded(DropdownButtonFormField<AmbiguousDateOrder>(
        key: ValueKey('order-${_context.ambiguousDateOrder}'),
        initialValue: _context.ambiguousDateOrder,
        isExpanded: true,
        decoration: InputDecoration(labelText: tr(context, '날짜 순서'), helperText: tr(context, '03/04/2024처럼 연도가 뒤에 오는 날짜를 읽는 순서')),
        items: [
          DropdownMenuItem(value: AmbiguousDateOrder.dayFirst, child: Text(tr(context, '일/월/연도 (03/04 = 4월 3일)'))),
          DropdownMenuItem(value: AmbiguousDateOrder.monthFirst, child: Text(tr(context, '월/일/연도 (03/04 = 3월 4일)'))),
        ],
        onChanged: (order) {
          if (order != null) _update(() => _context.ambiguousDateOrder = order);
        },
      ));

  // ───────── 요약·행 ─────────

  List<Widget> _summarySection(int importCount) {
    Widget value(String label, int n) => ListTile(dense: true, title: Text(label), trailing: Text('$n'));
    return [
      SectionHeader(tr(context, '요약')),
      value(tr(context, '전체 행'), _preview.rows.length),
      value(tr(context, '가져올 행'), importCount),
      value(tr(context, '오류(제외)'), _preview.errorCount),
      value(tr(context, '중복 의심'), _preview.duplicateCount),
      SwitchListTile(
        title: Text(tr(context, '중복 의심 행도 가져오기')),
        value: _includeDuplicates,
        onChanged: (v) => setState(() => _includeDuplicates = v),
      ),
      SwitchListTile(
        title: Text(tr(context, '문제 있는 행만 보기')),
        value: _showOnlyProblems,
        onChanged: (v) => setState(() => _showOnlyProblems = v),
      ),
    ];
  }

  Widget _rowTile(ImportedRow row) {
    final theme = Theme.of(context);
    final caption = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline);
    final details = [
      row.account,
      if (row.counterAccount != null) '→ ${row.counterAccount}',
      row.category,
      row.content,
    ].where((s) => s.isNotEmpty).join(' · ');
    final amount = row.amount, currency = row.currency;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(tr(context, '%lld행', [row.id]), style: caption),
          const SizedBox(width: 8),
          Expanded(
            child: Text('${row.day?.iso ?? '-'}  ${kindTitle(context, row.kind)}', maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          if (amount != null && currency != null) AmountText(Money(amount, currency), kind: row.kind),
        ]),
        if (details.isNotEmpty) Text(details, style: caption),
        for (final issue in row.issues)
          Text(issueMessage(context, issue),
              style: theme.textTheme.bodySmall?.copyWith(color: issue.isBlocking ? Colors.red : Colors.orange)),
        const Divider(height: 12),
      ]),
    );
  }

  Future<void> _commit() async {
    setState(() => _saving = true);
    try {
      final service = SpreadsheetService(ref.read(repositoryProvider));
      await service.commit(_preview, includeDuplicates: _includeDuplicates, fileName: widget.pending.fileName);
      await SavedMappings.save(_mapping, _header(_headerRow), dateOrder: _hasAmbiguousDates ? _context.ambiguousDateOrder : null);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        await showErrorDialog(context, tr(context, '저장하지 못했습니다'), '$e');
      }
    }
  }
}

/// 머리글이 같은 파일(같은 은행·카드사 양식)에 쓴 매핑을 기억한다.
/// 기기 설정(SharedPreferences)에만 두고 동기화하지 않는다. Swift `SavedMappings`(UserDefaults) 대응.
abstract final class SavedMappings {
  static const _prefix = 'importMapping.';
  static const _orderPrefix = 'importDateOrder.';

  static Future<({ColumnMapping mapping, AmbiguousDateOrder? dateOrder})?> load(List<String> header) async {
    final key = keyFor(header);
    if (key == null) return null;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefix + key);
    if (raw == null) return null;
    try {
      final mapping = ColumnMapping.fromJson((jsonDecode(raw) as Map).cast<String, dynamic>());
      final order = prefs.getString(_orderPrefix + key);
      return (
        mapping: mapping,
        dateOrder: AmbiguousDateOrder.values.where((o) => o.name == order).firstOrNull,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(ColumnMapping mapping, List<String> header, {AmbiguousDateOrder? dateOrder}) async {
    final key = keyFor(header);
    if (key == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefix + key, jsonEncode(mapping.toJson()));
    if (dateOrder != null) await prefs.setString(_orderPrefix + key, dateOrder.name);
  }

  /// 머리글을 다듬고 소문자로 바꿔 이은 키. 머리글이 모두 비었으면 null.
  static String? keyFor(List<String> header) {
    final normalized = header.map((h) => h.trim().toLowerCase()).toList();
    if (!normalized.any((h) => h.isNotEmpty)) return null;
    return normalized.join('\u001F');
  }
}
