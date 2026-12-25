import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../l10n/tr.dart';
import '../../ui/components.dart';
import '../spreadsheet/import_export_page.dart';
import 'settings_common.dart';

/// 가계부 초기화(가계부 주인만): 계정은 그대로 두고 기록만 지운다. 되돌릴 수 없어 두 번 확인한다.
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
        message: tr(context, '이 작업은 되돌릴 수 없습니다.'),
        confirm: tr(context, '초기화'),
        destructive: true);
    if (!really || !mounted) return;
    setState(() => _busy = true);
    try {
      await repo.resetLedger(everything: everything, name: (ko) => tr(context, ko));
      if (!mounted) return;
      showMessage(context, tr(context, '가계부를 초기화했습니다'));
      Navigator.of(context).pop();
    } catch (e) {
      debugPrint('reset failed ${e.runtimeType}');
      if (!mounted) return;
      setState(() => _busy = false);
      showMessage(context, tr(context, '초기화하지 못했습니다. 지운 기록은 없습니다.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = ref.watch(householdProvider).value?.name ?? '';
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, '가계부 초기화'))),
      body: SettingsBody(
        child: ListView(children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(tr(context, "'%@' 가계부의 기록을 지웁니다. 되돌릴 수 없으니 먼저 엑셀로 내보내 두세요.", [name])),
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
