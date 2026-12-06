import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../ui/components.dart';
import 'settings_common.dart';

/// 카드 문자 자동 입력 설정 방법. Swift MessageAutomationHelpView 대응.
/// iOS 단축어는 iPhone·Mac 에만 있으므로 그 밖의 기기(Android·Windows)는 '나중에 지원' 안내를 보여 준다.
class MessageAutomationHelpPage extends StatelessWidget {
  const MessageAutomationHelpPage({super.key});

  bool get _hasShortcuts =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS);

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr(context, '카드 문자 자동 입력'))),
        body: SettingsBody(child: _hasShortcuts ? _shortcuts(context) : _otherPlatforms(context)),
      );

  Widget _shortcuts(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(children: [
      _para(context, tr(context,
          "iPhone은 앱이 문자나 다른 앱 알림을 직접 읽지 못하게 막아 두었습니다. 대신 단축어 앱의 '자동화'로 카드 문자가 올 때 내용을 머니북에 넘기면 자동으로 기록됩니다.")),
      SectionHeader(tr(context, '설정 방법 (iPhone)')),
      _step(context, 1, tr(context, '단축어 앱 → 자동화 → 새로운 자동화')),
      _step(context, 2, tr(context,
          '\'메시지\' 선택 → \'보낸 사람\'에 카드사·은행 번호를 꼭 지정하고, \'메시지 내용 포함\'에 "승인" (베트남 은행이면 "VND") 입력')),
      _step(context, 3, tr(context, "'즉시 실행' 선택")),
      _step(context, 4, tr(context, "동작 추가 → 머니북 → '카드 문자로 거래 기록'")),
      _step(context, 5, tr(context, "'문자 내용'에 단축어 입력의 '메시지'를 넣고 완료")),
      SectionHeader(tr(context, '안전하게 쓰기')),
      _para(context, tr(context, '문자는 누구나 보낼 수 있습니다. 보낸 사람을 지정하지 않으면 다른 사람이 보낸 가짜 문자도 기록됩니다.')),
      _para(context, tr(context, "승인 취소 문자는 바로 지우지 않고 '확인할 승인 취소'로 모아 둡니다. 거래 화면에서 확인해야 원래 거래를 지웁니다.")),
      SectionHeader(tr(context, '다른 방법')),
      _para(context, tr(context,
          "메일로 오는 은행 알림도 같은 방법으로 '메일' 자동화에 연결할 수 있습니다. 메일은 보낸 사람을 속이기 쉬우니 문자 자동화를 먼저 쓰세요.")),
      _para(context, tr(context,
          "자동 입력이 어려우면 문자를 복사한 뒤 거래 화면 아래 붙여넣기 버튼을 누르세요. 여러 건은 '모아서 붙여넣기'로 한 번에 넣을 수 있습니다.")),
      const SizedBox(height: 8),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        child: Text(
          tr(context, '은행 앱 푸시 알림은 iPhone에서 읽을 방법이 없습니다. 은행 앱 설정에서 문자(SMS) 또는 메일 알림을 켜 두면 위 방법으로 자동 입력할 수 있습니다.'),
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
        ),
      ),
    ]);
  }

  Widget _otherPlatforms(BuildContext context) => ListView(children: [
        _para(context, tr(context, '이 기기에서 카드 문자를 자동으로 받아 기록하는 기능은 나중에 지원할 예정입니다.')),
        SectionHeader(tr(context, '지금 쓸 수 있는 방법')),
        _para(context, tr(context,
            "자동 입력이 어려우면 문자를 복사한 뒤 거래 화면 아래 붙여넣기 버튼을 누르세요. 여러 건은 '모아서 붙여넣기'로 한 번에 넣을 수 있습니다.")),
        SectionHeader(tr(context, '안전하게 쓰기')),
        _para(context, tr(context, '문자는 누구나 보낼 수 있습니다. 모르는 번호에서 온 문자는 붙여 넣지 마세요.')),
      ]);

  Widget _para(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
      );

  Widget _step(BuildContext context, int number, String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: theme.colorScheme.primary.withValues(alpha: 0.2), shape: BoxShape.circle),
          child: Text('$number', style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.bold)),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
      ]),
    );
  }
}
