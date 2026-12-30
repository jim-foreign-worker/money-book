import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/session.dart';
import '../../l10n/tr.dart';
import '../../services/analytics.dart';
import '../../services/install_source.dart';
import '../../services/legal_links.dart';

/// 사용 통계를 보내도 되는지 묻는 카드(EEA·영국·스위스, consent_region.dart). 답하기 전에는 모으지도 보내지도 않는다.
/// 답하지 않아도 앱은 그대로 쓸 수 있고 카드만 남는다. 자녀에게는 묻지 않는다(통계를 보내지 않는다).
class AnalyticsConsentCard extends ConsumerWidget {
  const AnalyticsConsentCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => ValueListenableBuilder<bool>(
        valueListenable: Analytics.instance.askConsent,
        builder: (context, ask, _) => ask ? const _Card() : const SizedBox.shrink(),
      );
}

class _Card extends ConsumerWidget {
  const _Card();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(cloudProvider) != null && ref.watch(sessionProvider).user != null;
    if (signedIn) {
      final role = ref.watch(myRoleProvider);
      if (role.value == null || role.isLoading || role.value == 'child') return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    Future<void> answer(bool agree) async {
      await setAnalyticsConsent(agree);
      if (agree) Analytics.instance.trackOnce('home_ready', {'signed_in': signedIn ? 'yes' : 'no'});
    }

    // 동의와 거절은 같은 모양·같은 크기로 둔다.
    Widget button(String key, String label, bool agree) => Expanded(
          child: OutlinedButton(key: ValueKey(key), onPressed: () => answer(agree), child: Text(tr(context, label), textAlign: TextAlign.center)),
        );
    return Card(
      key: const ValueKey('analyticsConsent'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr(context, '사용 통계를 보내도 될까요?'), style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          Text(tr(context, '어떤 기능을 쓰는지만 보냅니다. 금액·메모·이메일은 보내지 않고, 내 계정과 잇지 않습니다.'), style: theme.textTheme.bodyMedium),
          const SizedBox(height: 4),
          Text(tr(context, '이 기기에서 만든 무작위 번호로 구분합니다. 동의하지 않아도 모든 기능을 쓸 수 있고, 설정에서 언제든 바꿀 수 있습니다.'),
              style: theme.textTheme.bodyMedium),
          TextButton(
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            onPressed: () => openLegal(Localizations.localeOf(context).languageCode, LegalPage.privacy),
            child: Text(tr(context, '개인정보처리방침')),
          ),
          // 한쪽 글자만 두 줄이 되어도 높이를 맞춘다.
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              button('analyticsConsent.no', '동의 안 함', false),
              const SizedBox(width: 12),
              button('analyticsConsent.yes', '동의', true),
            ]),
          ),
        ]),
      ),
    );
  }
}
