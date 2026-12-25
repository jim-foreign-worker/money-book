import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../l10n/tr.dart';
import '../../ui/components.dart';
import '../spreadsheet/import_export_page.dart';
import 'settings_common.dart';

/// 가계부 초기화(가계부 주인만): 계정은 그대로 두고 기록만 지운다. 두 번 확인하고,
/// 30일 안에는 초기화한 기기에서 되돌릴 수 있다.
class ResetLedgerPage extends ConsumerStatefulWidget {
  const ResetLedgerPage({super.key});

  @override
  ConsumerState<ResetLedgerPage> createState() => _ResetLedgerPageState();
}

class _ResetLedgerPageState extends ConsumerState<ResetLedgerPage> {
  bool _everything = false;
  bool _busy = false;

  Future<void> _reset() async {
    final repo = ref.read(repositoryProvider);
    final everything = _everything;
    final count = await repo.resettableTransactionCount();
    if (!mounted) return;
    final ok = await confirmDialog(context,
        title: tr(context, '가계부를 초기화할까요?'),
        message: tr(context, everything ? '거래 %lld건과 계좌·예산·고정 지출을 지웁니다.' : '거래 %lld건을 지웁니다.', [count]),
        confirm: tr(context, '초기화'),
        destructive: true);
    if (!ok || !mounted) return;
    final really = await confirmDialog(context,
        title: tr(context, '정말 삭제할까요?'),
        message: tr(context, _undoNote),
        confirm: tr(context, '초기화'),
        destructive: true);
    if (!really || !mounted) return;
    setState(() => _busy = true);
    try {
      await repo.resetLedger(everything: everything, name: (ko) => tr(context, ko));
      if (!mounted) return;
      showMessage(context, tr(context, '가계부를 초기화했습니다. 30일 안에 되돌릴 수 있습니다.'));
      Navigator.of(context).pop();
    } catch (e) {
      debugPrint('reset failed ${e.runtimeType}');
      if (!mounted) return;
      setState(() => _busy = false);
      showMessage(context, tr(context, '초기화하지 못했습니다. 지운 기록은 없습니다.'));
    }
  }

  static const _undoNote = '30일 안에 이 기기의 이 화면에서 되돌릴 수 있습니다. 로그아웃하거나 앱을 지우면 되돌릴 수 없습니다.';

  Future<void> _restore(ResetBackup backup) async {
    final repo = ref.read(repositoryProvider);
    final ok = await confirmDialog(context,
        title: tr(context, '초기화를 되돌릴까요?'),
        message: tr(context, '지운 기록을 다시 넣습니다. 초기화한 뒤에 입력한 기록은 그대로 남습니다.'),
        confirm: tr(context, '기록 되돌리기'));
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      String? folder;
      try {
        folder = p.join((await getApplicationSupportDirectory()).path, 'attachments');
      } catch (_) {} // 폴더를 몰라도 저장해 둔 경로로 찾는다
      final done = await repo.restoreReset(backup.id, photoFolder: folder);
      if (!mounted) return;
      showMessage(
          context,
          [
            tr(context, '거래 %lld건을 되돌렸습니다.', [done.restored]),
            if (done.skipped > 0) tr(context, '계좌가 없거나 권한이 없는 %lld건은 되돌리지 못했습니다.', [done.skipped]),
          ].join(' '));
    } catch (e) {
      debugPrint('restore failed ${e.runtimeType}');
      if (mounted) showMessage(context, tr(context, '되돌리지 못했습니다. 다시 시도해 주세요.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = ref.watch(householdProvider).value?.name ?? '';
    final backups = ref.watch(resetBackupsProvider).value ?? const [];
    final day = DateFormat.yMMMd(Localizations.localeOf(context).toLanguageTag());
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, '가계부 초기화'))),
      body: SettingsBody(
        child: ListView(children: [
          if (backups.isNotEmpty) ...[
            SectionHeader(tr(context, '되돌릴 수 있는 초기화')),
            for (final b in backups)
              ListTile(
                key: ValueKey('reset.backup.${b.id}'),
                enabled: !_busy,
                leading: const Icon(Icons.history),
                title: Text(tr(context, '%@ · %lld건', [day.format(b.createdAt.toLocal()), b.transactionCount])),
                subtitle: Text(tr(context, '%@까지 되돌릴 수 있습니다.', [day.format(b.until.toLocal())])),
                trailing: TextButton(onPressed: _busy ? null : () => _restore(b), child: Text(tr(context, '기록 되돌리기'))),
              ),
            SectionFooter(tr(context, '이 기기에 없는 사진은 되돌아오지 않고, 가족이 입력한 기록은 내가 입력한 것으로 바뀝니다.')),
            const Divider(),
          ],
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(tr(context, "'%@' 가계부의 기록을 지웁니다. 중요한 기록은 먼저 엑셀로 내보내 두세요.", [name])),
          ),
          ListTile(
            key: const ValueKey('reset.export'),
            enabled: !_busy,
            leading: const Icon(Icons.table_chart_outlined),
            title: Text(tr(context, '엑셀로 내보내기')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ImportExportPage())),
          ),
          const Divider(),
          RadioGroup<bool>(
            groupValue: _everything,
            onChanged: (v) {
              if (v != null && !_busy) setState(() => _everything = v);
            },
            child: Column(children: [
              RadioListTile<bool>(
                key: const ValueKey('reset.transactions'),
                value: false,
                title: Text(tr(context, '거래만 지우기')),
                subtitle: Text(tr(context, '거래와 첨부 사진을 지웁니다. 계좌·예산·고정 지출은 남고, 계좌 잔액은 처음 잔액으로 돌아갑니다.')),
              ),
              RadioListTile<bool>(
                key: const ValueKey('reset.everything'),
                value: true,
                title: Text(tr(context, '계좌와 예산까지 지우기')),
                subtitle: Text(tr(context, '거래·첨부 사진·계좌·예산·고정 지출을 지우고 현금 계좌 하나로 다시 시작합니다.')),
              ),
            ]),
          ),
          SectionFooter(tr(context, _undoNote)),
          SectionFooter(tr(context, '분류와 직접 넣은 환율은 남습니다.')),
          SectionFooter(tr(context,
              '로그인해서 쓰는 가계부는 다른 기기와 가족의 화면에서도 지워집니다. 다른 구성원의 개인 계좌 기록과, 그 계좌와 이체한 공동 계좌는 남습니다.')),
          Padding(
            padding: const EdgeInsets.all(16),
            child: DestructiveButton(
              key: const ValueKey('reset.run'),
              onPressed: _busy ? null : _reset,
              label: tr(context, '가계부 초기화'),
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
        ]),
      ),
    );
  }
}
