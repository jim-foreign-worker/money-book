import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:powersync/powersync.dart' show SyncStatus;

import '../../app/session.dart';
import '../../data/providers.dart';
import '../../l10n/tr.dart';
import '../../services/cloud.dart';
import '../../ui/components.dart';
import '../settings/settings_common.dart';
import 'login_page.dart';

/// 계정의 가계부를 받아오는 중.
class SyncingPage extends ConsumerWidget {
  const SyncingPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider).user;
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(tr(context, user == null ? '잠시만 기다려 주세요' : '계정의 가계부를 받아오는 중입니다'), textAlign: TextAlign.center),
            if (user != null) ...[
              const SizedBox(height: 4),
              Text(tr(context, '인터넷에 연결되어 있어야 합니다'), style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 24),
              TextButton(
                onPressed: () => ref.read(sessionProvider.notifier).signOut(),
                child: Text(tr(context, '로그아웃')),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

/// 로그인 전 기록이 있고 계정에도 가계부가 있을 때.
class MergeChoicePage extends ConsumerStatefulWidget {
  const MergeChoicePage({super.key});

  @override
  ConsumerState<MergeChoicePage> createState() => _MergeChoicePageState();
}

class _MergeChoicePageState extends ConsumerState<MergeChoicePage> {
  bool _busy = false;

  Future<void> _discard() async {
    final ok = await confirmDialog(context,
        title: tr(context, '이 기기 기록을 지울까요?'),
        message: tr(context, '로그인 전에 이 기기에 쓴 기록이 지워지고 되살릴 수 없습니다. 계정의 가계부는 그대로입니다.'),
        confirm: tr(context, '지우기'),
        destructive: true);
    if (!ok) return;
    setState(() => _busy = true);
    await ref.read(sessionProvider.notifier).discardLocalRecords();
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.read(sessionProvider.notifier);
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, '이 기기의 기록'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(tr(context, '로그인 전에 이 기기에 쓴 기록이 있고, 계정에도 가계부가 있습니다. 이 기기의 기록을 어떻게 할까요?')),
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            key: const ValueKey('merge.keep'),
            leading: const Icon(Icons.cloud_upload_outlined),
            title: Text(tr(context, '계정에 올리기')),
            subtitle: Text(tr(context, '이 기기의 가계부가 계정에 따로 하나 더 생깁니다. 설정 → 가족과 함께 쓰기에서 가계부를 골라 씁니다.')),
            enabled: !_busy,
            onTap: () async {
              setState(() => _busy = true);
              await controller.keepLocalRecords();
            },
          ),
        ),
        Card(
          child: ListTile(
            key: const ValueKey('merge.discard'),
            leading: const Icon(Icons.delete_outline),
            title: Text(tr(context, '지우고 계정의 가계부 쓰기')),
            subtitle: Text(tr(context, '필요하면 먼저 엑셀로 내보낸 뒤 지우세요.')),
            enabled: !_busy,
            onTap: _discard,
          ),
        ),
        const SizedBox(height: 8),
        TextButton(onPressed: _busy ? null : controller.signOut, child: Text(tr(context, '로그아웃'))),
      ]),
    );
  }
}

/// 설정 → 계정: 로그인 정보, 이름, 동기화 상태, 로그아웃, 탈퇴.
class AccountPage extends ConsumerStatefulWidget {
  const AccountPage({super.key});

  @override
  ConsumerState<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends ConsumerState<AccountPage> {
  String? _name;

  @override
  void initState() {
    super.initState();
    if (ref.read(sessionProvider).user != null) {
      ref.read(cloudProvider)!.displayName().then((n) {
        if (mounted) setState(() => _name = n);
      }, onError: (_) {});
    }
  }

  Future<void> _editName() async {
    final name = await askName(context, title: tr(context, '가족에게 보이는 이름'), initial: _name ?? '');
    if (name == null || !mounted) return;
    await _guard(() => ref.read(cloudProvider)!.setDisplayName(name));
    if (mounted) setState(() => _name = name);
  }

  Future<void> _guard(Future<void> Function() run) async {
    try {
      await run();
    } on CloudException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr(context, e.message))));
    }
  }

  Future<void> _signOut() async {
    final controller = ref.read(sessionProvider.notifier);
    final pending = await controller.pendingUploads();
    if (!mounted) return;
    final ok = await confirmDialog(context,
        title: tr(context, '로그아웃할까요?'),
        message: [
          tr(context, '이 기기에서 계정의 가계부를 지웁니다. 계정에는 그대로 남아 있어 다시 로그인하면 받아옵니다.'),
          if (pending > 0) tr(context, '아직 서버에 올라가지 않은 변경이 %@건 있습니다. 지금 로그아웃하면 이 변경은 사라집니다.', [pending]),
        ].join('\n\n'),
        confirm: tr(context, '로그아웃'),
        destructive: pending > 0);
    if (!ok || !mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    await _guard(controller.signOut);
  }

  Future<void> _deleteAccount() async {
    final ok = await confirmDialog(context,
        title: tr(context, '계정을 삭제할까요?'),
        message: tr(context,
            '계정과 혼자 쓰는 가계부, 개인 계좌의 기록이 서버에서 지워지고 되살릴 수 없습니다. 함께 쓰는 가계부의 공동 기록은 다른 구성원을 위해 남고, 내가 주인이면 다른 어른 구성원에게 넘어갑니다. 어른 구성원이 없으면 그 가계부도 지워집니다.'),
        confirm: tr(context, '삭제'),
        destructive: true);
    if (!ok || !mounted) return;
    final really = await confirmDialog(context,
        title: tr(context, '정말 삭제할까요?'), message: tr(context, '이 작업은 되돌릴 수 없습니다.'), confirm: tr(context, '계정 삭제'), destructive: true);
    if (!really || !mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    await _guard(ref.read(sessionProvider.notifier).deleteAccount);
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(sessionProvider).user;
    if (user == null) return const LoginPage();
    final db = ref.watch(repositoryProvider).db;
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, '계정'))),
      body: SettingsBody(
        child: ListView(children: [
          ListTile(
            leading: const Icon(Icons.alternate_email),
            title: Text(user.email.isEmpty ? tr(context, '로그인됨') : user.email),
            subtitle: Text(tr(context, '로그인한 계정')),
          ),
          ListTile(
            leading: const Icon(Icons.badge_outlined),
            title: Text(_name ?? '…'),
            subtitle: Text(tr(context, '가족에게 보이는 이름')),
            trailing: const Icon(Icons.edit_outlined),
            onTap: _name == null ? null : _editName,
          ),
          StreamBuilder<SyncStatus>(
            stream: db.statusStream,
            initialData: db.currentStatus,
            builder: (context, snap) {
              final s = snap.data!;
              final last = s.lastSyncedAt;
              final state = s.uploading || s.downloading
                  ? tr(context, '동기화 중')
                  : s.connected
                      ? tr(context, '연결됨')
                      : tr(context, '오프라인 · 연결되면 자동으로 동기화합니다');
              return ListTile(
                leading: Icon(s.connected ? Icons.cloud_done_outlined : Icons.cloud_off_outlined),
                title: Text(state),
                subtitle: last == null
                    ? null
                    : Text(tr(context, '마지막 동기화 %@', [MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(last.toLocal()))])),
              );
            },
          ),
          ValueListenableBuilder<int>(
            valueListenable: rejectedUploads,
            builder: (context, n, _) => n == 0
                ? const SizedBox.shrink()
                : SectionFooter(tr(context, '서버가 받지 않은 변경 %@건이 있습니다. 이 기기에 따로 보관해 두었습니다.', [n])),
          ),
          const SizedBox(height: 16),
          ListTile(
            key: const ValueKey('account.signOut'),
            leading: const Icon(Icons.logout),
            title: Text(tr(context, '로그아웃')),
            onTap: _signOut,
          ),
          ListTile(
            key: const ValueKey('account.delete'),
            leading: Icon(Icons.person_remove_outlined, color: Theme.of(context).colorScheme.error),
            title: Text(tr(context, '계정 삭제'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
            onTap: _deleteAccount,
          ),
        ]),
      ),
    );
  }
}
