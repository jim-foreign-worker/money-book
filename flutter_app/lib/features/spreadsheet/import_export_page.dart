import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/local_day.dart';
import '../../core/spreadsheet/export_builder.dart';
import '../../core/spreadsheet/import_parser.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../l10n/tr.dart';
import '../../services/spreadsheet_service.dart';
import '../../ui/components.dart';
import 'import_preview_page.dart';
import 'reconcile_page.dart';
import 'spreadsheet_l10n.dart';

/// 엑셀 업로드(F23)·다운로드(F14). Swift ImportExportView 이식.
/// 데스크톱에서는 탭으로, 휴대폰에서는 설정에서 밀어 넣어 연다.
class ImportExportPage extends ConsumerStatefulWidget {
  const ImportExportPage({super.key});

  @override
  ConsumerState<ImportExportPage> createState() => _ImportExportPageState();
}

class _ImportExportPageState extends ConsumerState<ImportExportPage> {
  ExportFormat _format = ExportFormat.xlsx;
  bool _busy = false;

  /// 형식·기간 버튼을 같은 폭으로 맞춘다(칸도 같은 폭으로 나뉜다).
  static const _segmentWidth = 240.0;

  /// 내보낼 기간. null 이면 전체.
  DayRange? _range;

  /// 빠른 기간: 이번 달 · 지난달 · 올해.
  List<(String, DayRange)> _presets() {
    final today = LocalDay.today();
    final month = today.yearMonth;
    return [
      ('이번 달', DayRange.month(month)),
      ('지난달', DayRange.month(month.previous)),
      ('올해', DayRange(YearMonth(month.year, 1).firstDay, YearMonth(month.year, 12).lastDay)),
    ];
  }

  Future<void> _pickRange() async {
    final today = LocalDay.today();
    final initial = _range ?? DayRange.month(today.yearMonth);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(1990),
      lastDate: DateTime(2100),
      initialDateRange: DateTimeRange(start: initial.lowerBound.startDate, end: initial.upperBound.startDate),
      helpText: tr(context, '내보낼 기간'),
    );
    if (picked == null || !mounted) return;
    setState(() => _range = DayRange(LocalDay.fromDateTime(picked.start), LocalDay.fromDateTime(picked.end)));
  }

  String _rangeText(BuildContext context, DayRange range) {
    final format = DateFormat.yMMMd(Localizations.localeOf(context).toLanguageTag());
    return '${format.format(range.lowerBound.startDate)} – ${format.format(range.upperBound.startDate)}';
  }

  SpreadsheetService get _service => SpreadsheetService(ref.read(repositoryProvider));

  @override
  Widget build(BuildContext context) {
    final batches = ref.watch(importBatchesProvider);
    final fields = ImportField.templateFields.map((f) => fieldTitle(context, f)).join(', ');

    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, '엑셀')),
        bottom: _busy
            ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2))
            : null,
      ),
      body: constrainedBody(
        ListView(
          children: [
            SectionHeader(tr(context, '업로드')),
            ListTile(
              leading: const Icon(Icons.file_download_outlined),
              title: Text(tr(context, '엑셀·CSV 파일 가져오기')),
              enabled: !_busy,
              onTap: _import,
            ),
            Builder(
              builder: (tileContext) => ListTile(
                leading: const Icon(Icons.note_add_outlined),
                title: Text(tr(context, '업로드 템플릿 받기')),
                enabled: !_busy,
                onTap: () => _deliver(
                  tileContext,
                  () async => ExportBuilder.templateXLSX(),
                  'money-book-template.xlsx',
                  ExportFormat.xlsx,
                ),
              ),
            ),
            SectionFooter(tr(context, '열: %@. 다른 머리글(거래일자, 적요 등)과 은행 내역의 출금·입금 열도 자동으로 알아봅니다.', [fields])),

            SectionHeader(tr(context, '대사')),
            ListTile(
              leading: const Icon(Icons.fact_check_outlined),
              title: Text(tr(context, '은행 명세서 대사')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ReconcilePage())),
            ),
            SectionFooter(tr(context, '명세서 잔액을 검증하고, 결제·환불을 상계한 뒤 가계부와 맞춰 봅니다.')),

            SectionHeader(tr(context, '다운로드')),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  Text(tr(context, '형식')),
                  SizedBox(
                    width: _segmentWidth,
                    child: SegmentedButton<ExportFormat>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: ExportFormat.xlsx, label: Text(tr(context, 'Excel (.xlsx)'))),
                      ButtonSegment(value: ExportFormat.csv, label: Text(tr(context, 'CSV'))),
                    ],
                    selected: {_format},
                    onSelectionChanged: (s) => setState(() => _format = s.first),
                  ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  Text(tr(context, '기간')),
                  SizedBox(
                    width: _segmentWidth,
                    child: SegmentedButton<bool>(
                    key: const Key('export.rangeMode'),
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: false, label: Text(tr(context, '전체'))),
                      ButtonSegment(value: true, label: Text(tr(context, '기간 지정'))),
                    ],
                    selected: {_range != null},
                    onSelectionChanged: (s) => setState(() => _range = s.first ? DayRange.month(LocalDay.today().yearMonth) : null),
                  ),
                  ),
                ],
              ),
            ),
            if (_range case final range?) ...[
              ListTile(
                key: const Key('export.range'),
                leading: const Icon(Icons.date_range_outlined),
                title: Text(_rangeText(context, range)),
                subtitle: Text(tr(context, '눌러서 시작일·종료일 바꾸기')),
                enabled: !_busy,
                onTap: _pickRange,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(spacing: 8, children: [
                  for (final (label, preset) in _presets())
                    ChoiceChip(
                      label: Text(tr(context, label)),
                      selected: range == preset,
                      onSelected: _busy ? null : (_) => setState(() => _range = preset),
                    ),
                ]),
              ),
            ],
            Builder(
              builder: (tileContext) => ListTile(
                key: const Key('export.run'),
                leading: const Icon(Icons.ios_share),
                title: Text(tr(context, _range == null ? '전체 거래 내보내기' : '선택한 기간 거래 내보내기')),
                enabled: !_busy,
                onTap: () {
                  final format = _format;
                  final range = _range;
                  final name = range == null
                      ? 'money-book-${LocalDay.today().iso}'
                      : 'money-book-${range.lowerBound.iso}_${range.upperBound.iso}';
                  _deliver(tileContext, () => _service.export(format, range: range), '$name.${format.extension}', format);
                },
              ),
            ),

            SectionHeader(tr(context, '업로드 기록')),
            ...batches.when(
              data: (list) => list.isEmpty
                  ? [
                      ListTile(
                        title: Text(tr(context, '아직 없습니다.'), style: TextStyle(color: Theme.of(context).colorScheme.outline)),
                      ),
                    ]
                  : [for (final batch in list) _batchTile(batch)],
              loading: () => [
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ],
              error: (e, _) => [ListTile(title: Text('$e'))],
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _batchTile(ImportBatch batch) {
    final created = DateTime.tryParse(batch.createdAt)?.toLocal();
    final when = created == null ? '' : DateFormat.yMMMd(localeOf(context)).add_jm().format(created);
    return ListTile(
      title: Text(batch.fileName),
      subtitle: Text(tr(context, '%@ · %lld건', [when, batch.rowCount])),
      trailing: TextButton(
        style: TextButton.styleFrom(foregroundColor: Colors.red),
        onPressed: _busy ? null : () => _undo(batch),
        child: Text(tr(context, '되돌리기')),
      ),
    );
  }

  // ───────── 동작 ─────────

  Future<void> _import() async {
    try {
      final file = await SpreadsheetService.pickSpreadsheet();
      if (file == null || !mounted) return;
      setState(() => _busy = true);
      final table = SpreadsheetService.readTable(file.bytes, file.name);
      final importContext = await _service.importContext();
      if (!mounted) return;
      setState(() => _busy = false);
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => ImportPreviewPage(
            pending: PendingImport(fileName: file.name, table: table, context: importContext),
          ),
        ),
      );
    } catch (e) {
      if (mounted) await showErrorDialog(context, tr(context, '오류'), _errorText(e));
    } finally {
      if (mounted && _busy) setState(() => _busy = false);
    }
  }

  Future<void> _deliver(BuildContext anchor, Future<Uint8List> Function() build, String fileName, ExportFormat format) async {
    setState(() => _busy = true);
    try {
      final bytes = await build();
      if (!anchor.mounted) return;
      await SpreadsheetService.deliverFile(anchor, bytes, fileName, format.mimeType);
    } catch (e) {
      if (mounted) await showErrorDialog(context, tr(context, '오류'), _errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _undo(ImportBatch batch) async {
    final ok = await confirmDialog(
      context,
      title: tr(context, '이 업로드로 들어온 거래 %lld건을 삭제할까요?', [batch.rowCount]),
      message: tr(context, '새로 만든 계좌와 분류는 남습니다.'),
      confirm: tr(context, '삭제'),
      destructive: true,
    );
    if (!ok) return;
    try {
      await _service.undo(batch.id);
    } catch (e) {
      if (mounted) await showErrorDialog(context, tr(context, '오류'), _errorText(e));
    }
  }

  String _errorText(Object e) => e is SpreadsheetError ? tr(context, e.messageKey) : '$e';
}
