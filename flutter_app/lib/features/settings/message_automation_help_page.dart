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
      const _FlowDiagram(),
      SectionHeader(tr(context, '설정 방법 (iPhone)')),
      _step(context, 1, tr(context, '단축어 앱 → 자동화 → 새로운 자동화'), const _Step1Mock()),
      _step(context, 2, tr(context,
          '\'메시지\' 선택 → \'보낸 사람\'에 카드사·은행 번호를 꼭 지정하고, \'메시지 내용 포함\'에 "승인" (베트남 은행이면 "VND") 입력'), const _Step2Mock()),
      _step(context, 3, tr(context, "'즉시 실행' 선택"), const _Step3Mock()),
      _step(context, 4, tr(context, "동작 추가 → 머니북 → '카드 문자로 거래 기록'"), const _Step4Mock()),
      _step(context, 5, tr(context, "'문자 내용'에 단축어 입력의 '메시지'를 넣고 완료"), const _Step5Mock()),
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

  Widget _step(BuildContext context, int number, String text, [Widget? mock]) {
    final theme = Theme.of(context);
    final row = Padding(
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
    if (mock == null) return row;
    // 그림은 번호 동그라미 오른쪽, 글과 같은 줄에서 시작한다.
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      row,
      Padding(padding: const EdgeInsets.fromLTRB(48, 2, 16, 10), child: _MockPanel(child: mock)),
    ]);
  }
}

// ── 그림 ───────────────────────────────────────────────────────────────
// 단축어 앱 화면을 그대로 캡처하면 iOS 버전·언어마다 달라지고 Apple 아이콘을 쓸 수 없어서,
// 핵심 칸만 단순하게 다시 그린다. 문구는 단계 설명과 같은 번역을 쓴다.

/// 머니북 앱 아이콘(모서리 둥근 사각형).
class _AppIcon extends StatelessWidget {
  const _AppIcon({this.size = 22});
  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.23),
        child: Image.asset('assets/images/app_icon.png', width: size, height: size),
      );
}

/// 단축어 앱을 가리키는 일반 타일(Apple 아이콘 대신).
class _ShortcutsTile extends StatelessWidget {
  const _ShortcutsTile({this.size = 22});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.23),
          gradient: const LinearGradient(
              begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF5B6CF2), Color(0xFFE0457B)]),
        ),
        child: Icon(Icons.layers_rounded, size: size * 0.62, color: Colors.white),
      );
}

class _MockPanel extends StatelessWidget {
  const _MockPanel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: DefaultTextStyle.merge(style: Theme.of(context).textTheme.labelMedium, child: child),
    );
  }
}

/// 다음 단계로 넘어가는 작은 화살표.
class _Chevron extends StatelessWidget {
  const _Chevron();
  @override
  Widget build(BuildContext context) =>
      Icon(Icons.chevron_right, size: 18, color: Theme.of(context).colorScheme.outline);
}

/// 단축어 화면의 버튼·칸처럼 보이는 알약 모양.
class _Pill extends StatelessWidget {
  const _Pill({required this.label, this.leading, this.filled = false});
  final String label;
  final Widget? leading;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: filled ? scheme.primary : scheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: filled ? null : Border.all(color: scheme.outlineVariant),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (leading != null) ...[leading!, const SizedBox(width: 5)],
        Flexible(
          child: Text(label,
              style: TextStyle(color: filled ? scheme.onPrimary : null, fontWeight: filled ? FontWeight.w600 : null)),
        ),
      ]),
    );
  }
}

/// 단축어 변수 칩(파란 바탕). '메시지' 같은 입력값.
class _VariableChip extends StatelessWidget {
  const _VariableChip(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: const Color(0xFF2F7CF6), borderRadius: BorderRadius.circular(6)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.chat_bubble, size: 12, color: Colors.white),
          const SizedBox(width: 4),
          Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
        ]),
      );
}

/// 맨 위 흐름도: 카드 문자 → 단축어 → 머니북 → 자동 기록.
class _FlowDiagram extends StatelessWidget {
  const _FlowDiagram();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget node(Widget icon, String label) => Expanded(
          child: Column(children: [
            SizedBox(height: 40, child: Center(child: icon)),
            const SizedBox(height: 6),
            Text(label,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w600)),
          ]),
        );
    Widget arrow() => Padding(
          padding: const EdgeInsets.only(bottom: 22),
          child: Icon(Icons.arrow_forward_rounded, size: 18, color: scheme.outline),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: _MockPanel(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            node(
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(color: const Color(0xFF34C759), borderRadius: BorderRadius.circular(9)),
                  child: const Icon(Icons.chat_bubble, size: 20, color: Colors.white),
                ),
                tr(context, '카드 문자')),
            arrow(),
            node(const _ShortcutsTile(size: 36), tr(context, '단축어')),
            arrow(),
            node(const _AppIcon(size: 36), tr(context, '머니북')),
            arrow(),
            node(Icon(Icons.check_circle_rounded, size: 36, color: scheme.primary), tr(context, '자동 기록')),
          ]),
        ),
      ),
    );
  }
}

class _Step1Mock extends StatelessWidget {
  const _Step1Mock();
  @override
  Widget build(BuildContext context) => Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 4,
        runSpacing: 6,
        children: [
          _Pill(label: tr(context, '단축어'), leading: const _ShortcutsTile(size: 18)),
          const _Chevron(),
          _Pill(label: tr(context, '자동화')),
          const _Chevron(),
          _Pill(label: tr(context, '새로운 자동화'), filled: true),
        ],
      );
}

class _Step2Mock extends StatelessWidget {
  const _Step2Mock();
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget field(String name, Widget value) => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(children: [
            Expanded(child: Text(name)),
            const SizedBox(width: 8),
            Flexible(child: value),
          ]),
        );
    final highlight = TextStyle(color: scheme.primary, fontWeight: FontWeight.w700);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(color: const Color(0xFF34C759), borderRadius: BorderRadius.circular(5)),
          child: const Icon(Icons.chat_bubble, size: 13, color: Colors.white),
        ),
        const SizedBox(width: 8),
        Text(tr(context, '메시지'), style: const TextStyle(fontWeight: FontWeight.w700)),
      ]),
      const Divider(height: 14),
      field(tr(context, '보낸 사람'), Text(tr(context, '카드사·은행 번호'), textAlign: TextAlign.end, style: highlight)),
      field(tr(context, '메시지 내용 포함'), Text('"승인" / "VND"', textAlign: TextAlign.end, style: highlight)),
    ]);
  }
}

class _Step3Mock extends StatelessWidget {
  const _Step3Mock();
  @override
  Widget build(BuildContext context) => Row(children: [
        Icon(Icons.radio_button_checked, size: 18, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 8),
        Flexible(child: Text(tr(context, '즉시 실행'), style: const TextStyle(fontWeight: FontWeight.w600))),
      ]);
}

class _Step4Mock extends StatelessWidget {
  const _Step4Mock();
  @override
  Widget build(BuildContext context) => Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 4,
        runSpacing: 6,
        children: [
          _Pill(label: tr(context, '동작 추가'), leading: const Icon(Icons.add, size: 14)),
          const _Chevron(),
          _Pill(label: tr(context, '머니북'), leading: const _AppIcon(size: 18)),
          const _Chevron(),
          _Pill(label: tr(context, '카드 문자로 거래 기록'), filled: true),
        ],
      );
}

class _Step5Mock extends StatelessWidget {
  const _Step5Mock();
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const _AppIcon(size: 22),
          const SizedBox(width: 8),
          Flexible(
              child: Text(tr(context, '카드 문자로 거래 기록'), style: const TextStyle(fontWeight: FontWeight.w700))),
        ]),
        const SizedBox(height: 8),
        Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 4, children: [
          Text(tr(context, '문자 내용')),
          _VariableChip(tr(context, '메시지')),
        ]),
      ]);
}
