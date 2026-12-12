import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/session.dart';
import '../../data/providers.dart';
import '../../l10n/tr.dart';
import '../../services/cloud.dart';
import '../../ui/components.dart';
import '../settings/settings_common.dart';
import 'login_page.dart';
import '../../services/analytics.dart';

/// 역할 이름.
String roleTitle(BuildContext context, String role) => tr(context, switch (role) {
      'owner' => '주인',
      'admin' => '관리자',
      'child' => '자녀',
      _ => '구성원',
    });

/// 설정 → 가족과 함께 쓰기: 가계부 고르기, 구성원, 초대(어른·자녀), 초대 코드로 참여.
class FamilyPage extends ConsumerStatefulWidget {
  const FamilyPage({super.key});

  @override
  ConsumerState<FamilyPage> createState() => _FamilyPageState();
}

class _FamilyPageState extends ConsumerState<FamilyPage> {
  final _code = TextEditingController();
  Future<List<FamilyMember>>? _members;
  String? _membersOf;
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  CloudService get _cloud => ref.read(cloudProvider)!;

  void _loadMembers(String householdId, {bool force = false}) {
    if (_membersOf == householdId && !force) return;
    _membersOf = householdId;
    _members = _cloud.members(householdId);
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } on CloudException catch (e) {
      if (mounted) showMessage(context, tr(context, e.message));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _invite({required bool child}) async {
    if (child && !await _askGuardianConsent()) return;
    final householdId = ref.read(repositoryProvider).householdId;
    String? code;
    await _run(() async => code = await _cloud.createInvite(householdId, child: child));
    if (code != null) Analytics.instance.track('invite_created', {'role': child ? 'child' : 'adult'});
    if (code != null && mounted) await _showCode(code!, child: child);
  }

  /// 자녀 초대: 만 14세 미만 아동의 가입은 법정대리인 동의가 필요하다(개인정보 보호법).
  Future<bool> _askGuardianConsent() async {
    var agreed = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(tr(context, '자녀 초대')),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr(context, '자녀는 이 코드로 가입해 이 가계부에 들어옵니다. 부모(주인·관리자)는 자녀의 개인 계좌와 기록을 볼 수 있지만 고칠 수는 없고, 자녀 화면에는 부모님이 볼 수 있다고 항상 표시됩니다.')),
            const SizedBox(height: 12),
            CheckboxListTile(
              key: const ValueKey('family.consent'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: agreed,
              onChanged: (v) => setState(() => agreed = v ?? false),
              title: Text(tr(context, '저는 이 자녀의 법정대리인(부모 등)이며, 자녀의 가입과 개인정보 처리에 동의합니다.')),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr(context, '취소'))),
            TextButton(onPressed: agreed ? () => Navigator.pop(context, true) : null, child: Text(tr(context, '초대 코드 만들기'))),
          ],
        ),
      ),
    );
    return ok ?? false;
  }

  Future<void> _showCode(String code, {required bool child}) => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr(context, child ? '자녀 초대 코드' : '초대 코드')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            SelectableText(code, key: const ValueKey('family.code'), style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            Text(tr(context, child
                ? '자녀가 머니북 로그인 화면에서 \'만 14세 미만인가요?\'를 누르고 이 코드를 넣습니다. 7일 동안, 한 번 쓸 수 있습니다.'
                : '초대받은 사람이 로그인한 뒤 설정 → 가족과 함께 쓰기에서 이 코드를 넣습니다. 7일 동안, 한 번 쓸 수 있습니다.')),
          ]),
          actions: [
            TextButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: code));
                showMessage(context, tr(context, '복사했습니다'));
              },
              child: Text(tr(context, '복사')),
            ),
            TextButton(
              onPressed: () => SharePlus.instance.share(ShareParams(text: tr(context, '머니북 초대 코드: %@', [code]))),
              child: Text(tr(context, '공유')),
            ),
            TextButton(onPressed: () => Navigator.pop(context), child: Text(tr(context, '닫기'))),
          ],
        ),
      );

  Future<void> _join() async {
    final code = _code.text.trim();
    if (code.isEmpty) return;
    await _run(() async {
      final household = await _cloud.acceptInvite(code);
      Analytics.instance.track('invite_accepted');
      _code.clear();
      final opened = await ref.read(sessionProvider.notifier).openJoinedHousehold(household);
      if (mounted) showMessage(context, tr(context, opened ? '가계부에 들어왔습니다' : '들어왔습니다. 가계부를 받아오면 여기서 고를 수 있습니다'));
    });
  }

  Future<void> _remove(FamilyMember m, {required bool self}) async {
    final ok = await confirmDialog(context,
        title: tr(context, self ? '이 가계부에서 나갈까요?' : '%@ 님을 내보낼까요?', [m.name]),
        message: tr(context, self ? '이 가계부의 기록이 이 기기에서 사라집니다. 다시 들어오려면 초대 코드가 필요합니다.' : '그 사람의 개인 계좌와 기록은 이 가계부에서 사라집니다.'),
        confirm: tr(context, self ? '나가기' : '내보내기'),
        destructive: true);
    if (!ok) return;
    final householdId = ref.read(repositoryProvider).householdId;
    await _run(() async {
      await _cloud.removeMember(householdId, m.userId);
      if (self) {
        await ref.read(sessionProvider.notifier).leftHousehold(householdId);
      } else {
        setState(() => _loadMembers(householdId, force: true));
      }
    });
  }

  /// 자녀를 어른 구성원으로: 그 사람의 개인 계좌·기록을 부모도 더 이상 보지 않는다.
  Future<void> _promote(FamilyMember m) async {
    final ok = await confirmDialog(context,
        title: tr(context, '%@ 님을 어른 구성원으로 바꿀까요?', [m.name]),
        message: tr(context, '이제 %@ 님의 개인 계좌와 기록은 본인만 봅니다. 공동 계좌는 계속 함께 씁니다. 다시 자녀로 되돌릴 수는 없습니다.', [m.name]),
        confirm: tr(context, '바꾸기'));
    if (!ok) return;
    final householdId = ref.read(repositoryProvider).householdId;
    await _run(() async {
      await _cloud.promoteChild(householdId, m.userId);
      if (mounted) setState(() => _loadMembers(householdId, force: true));
    });
  }

  /// 주인 넘기기: 넘긴 뒤 나는 관리자로 남고, 원하면 그다음에 나갈 수 있다.
  Future<void> _transfer(FamilyMember m) async {
    final ok = await confirmDialog(context,
        title: tr(context, '%@ 님에게 가계부 주인을 넘길까요?', [m.name]),
        message: tr(context,
            '넘기면 나는 관리자가 되고, 그다음에는 이 가계부에서 나갈 수 있습니다. 공동 계좌와 기록은 가계부에 그대로 남습니다. 되돌리려면 새 주인이 다시 넘겨줘야 합니다.'),
        confirm: tr(context, '넘기기'),
        destructive: true);
    if (!ok) return;
    final householdId = ref.read(repositoryProvider).householdId;
    await _run(() async {
      await _cloud.transferOwnership(householdId, m.userId);
      if (!mounted) return;
      setState(() => _loadMembers(householdId, force: true));
      showMessage(context, tr(context, '%@ 님이 이제 가계부 주인입니다', [m.name]));
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (session.user == null) return const LoginPage();
    final me = session.user!.id;
    final repo = ref.watch(repositoryProvider);
    final households = ref.watch(householdsProvider).value ?? const [];
    final role = ref.watch(myRoleProvider).value;
    final canInvite = role == 'owner' || role == 'admin';
    _loadMembers(repo.householdId);

    return Scaffold(
      appBar: AppBar(title: Text(tr(context, '가족과 함께 쓰기'))),
      body: SettingsBody(
        child: ListView(children: [
          if (households.length > 1) ...[
            SectionHeader(tr(context, '가계부')),
            RadioGroup<String>(
              groupValue: repo.householdId,
              onChanged: (id) {
                if (id != null) ref.read(sessionProvider.notifier).switchHousehold(id);
              },
              child: Column(children: [
                for (final h in households)
                  RadioListTile<String>(value: h.id, title: Text(h.name), subtitle: h.ownerId == me ? Text(tr(context, '내가 만든 가계부')) : null),
              ]),
            ),
          ],

          SectionHeader(tr(context, '구성원')),
          FutureBuilder<List<FamilyMember>>(
            future: _members,
            builder: (context, snap) {
              if (snap.hasError) {
                return ListTile(
                  leading: const Icon(Icons.cloud_off_outlined),
                  title: Text(tr(context, snap.error is CloudException ? (snap.error! as CloudException).message : '인터넷 연결을 확인해 주세요')),
                  trailing: IconButton(
                    icon: const Icon(Icons.refresh),
                    onPressed: () => setState(() => _loadMembers(repo.householdId, force: true)),
                  ),
                );
              }
              if (!snap.hasData) return const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator());
              return Column(children: [
                for (final m in snap.data!)
                  ListTile(
                    leading: Icon(m.role == 'child' ? Icons.child_care : Icons.person_outline),
                    title: Text(m.userId == me ? tr(context, '%@ (나)', [m.name]) : m.name),
                    subtitle: Text(roleTitle(context, m.role)),
                    trailing: _memberAction(m, me: me, myRole: role),
                  ),
              ]);
            },
          ),
          if (role == 'child') SectionFooter(tr(context, '부모님(주인·관리자)이 내 개인 계좌와 기록을 볼 수 있어요. 고칠 수는 없어요.')),
          if (role == 'owner' || role == 'admin')
            SectionFooter(tr(context, '공동 계좌는 모두가 보고, 개인 계좌는 만든 사람만 봅니다. 자녀의 개인 계좌는 주인·관리자도 볼 수 있습니다.')),
          if (role == 'owner')
            SectionFooter(tr(context, '자녀가 자라 더 볼 필요가 없으면 자녀 옆 버튼으로 어른 구성원으로 바꾸세요. 그때부터 개인 계좌는 본인만 봅니다.')),

          if (canInvite) ...[
            SectionHeader(tr(context, '초대')),
            ListTile(
              key: const ValueKey('family.inviteAdult'),
              leading: const Icon(Icons.person_add_alt),
              title: Text(tr(context, '가족·연인·친구 초대')),
              enabled: !_busy,
              onTap: () => _invite(child: false),
            ),
            ListTile(
              key: const ValueKey('family.inviteChild'),
              leading: const Icon(Icons.child_care),
              title: Text(tr(context, '자녀 초대')),
              subtitle: Text(tr(context, '만 14세 미만은 부모의 동의로만 가입할 수 있습니다')),
              enabled: !_busy,
              onTap: () => _invite(child: true),
            ),
          ],

          SectionHeader(tr(context, '초대 코드로 참여')),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('family.joinCode'),
                  controller: _code,
                  decoration: InputDecoration(labelText: tr(context, '초대 코드'), border: const OutlineInputBorder()),
                  onSubmitted: (_) => _join(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(onPressed: _busy ? null : _join, child: Text(tr(context, '참여'))),
            ]),
          ),
          if (_busy) const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator()),
          const SizedBox(height: 24),
        ]),
      ),
    );
  }

  Widget? _memberAction(FamilyMember m, {required String me, required String? myRole}) {
    if (m.role == 'owner') return null;
    final self = m.userId == me;
    final canRemove = self || myRole == 'owner' || (myRole == 'admin' && (m.role == 'member' || m.role == 'child'));
    if (!canRemove) return null;
    final remove = IconButton(
      tooltip: tr(context, self ? '나가기' : '내보내기'),
      icon: Icon(self ? Icons.logout : Icons.person_remove_outlined),
      onPressed: _busy ? null : () => _remove(m, self: self),
    );
    if (myRole != 'owner' || self) return remove;
    // 주인만: 자녀는 어른으로 바꾸고, 어른 구성원에게는 주인을 넘긴다(서버 규칙과 같다).
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (m.role == 'child')
        IconButton(
          key: ValueKey('family.promote.${m.userId}'),
          tooltip: tr(context, '어른 구성원으로 바꾸기'),
          icon: const Icon(Icons.how_to_reg_outlined),
          onPressed: _busy ? null : () => _promote(m),
        )
      else
        IconButton(
          key: ValueKey('family.transfer.${m.userId}'),
          tooltip: tr(context, '가계부 주인 넘기기'),
          icon: const Icon(Icons.key_outlined),
          onPressed: _busy ? null : () => _transfer(m),
        ),
      remove,
    ]);
  }
}
