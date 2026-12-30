import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/session.dart';
import '../../l10n/tr.dart';
import '../../services/analytics.dart';

/// 새로 설치한 기기에서 첫 거래를 저장한 뒤 한 번 묻는 카드. 답하거나 닫으면 다시 나오지 않는다.
/// 자녀 계정에는 묻지 않는다(역할을 알기 전에도 보이지 않는다).
class HeardFromCard extends ConsumerWidget {
  const HeardFromCard({super.key});

  static const answers = {
    'friend': '지인 추천',
    'search': '인터넷 검색',
    'store': '앱 스토어',
    'community': '카페·커뮤니티',
    'social': 'SNS·영상',
    'other': '기타',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) => ValueListenableBuilder<bool>(
        valueListenable: Analytics.instance.askHeardFrom,
        builder: (context, ask, _) => ask ? const _Card() : const SizedBox.shrink(),
      );
}

class _Card extends ConsumerWidget {
  const _Card();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(cloudProvider) != null && ref.watch(sessionProvider).user != null) {
      final role = ref.watch(myRoleProvider);
      if (role.value == null || role.isLoading || role.value == 'child') return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    return Card(
      key: const ValueKey('heardFrom'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 4, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(tr(context, '머니북을 어떻게 알게 되셨나요?'), style: theme.textTheme.titleSmall)),
            IconButton(
              key: const ValueKey('heardFrom.skip'),
              tooltip: tr(context, '닫기'),
              icon: const Icon(Icons.close),
              onPressed: () => Analytics.instance.answerHeardFrom('skip'),
            ),
          ]),
          Wrap(spacing: 8, children: [
            for (final MapEntry(:key, :value) in HeardFromCard.answers.entries)
              ActionChip(
                key: ValueKey('heardFrom.$key'),
                label: Text(tr(context, value)),
                onPressed: () => Analytics.instance.answerHeardFrom(key),
              ),
          ]),
          Padding(
            padding: const EdgeInsets.only(top: 4, right: 12),
            child: Text(tr(context, '답은 계정과 잇지 않고 통계에만 씁니다.'), style: theme.textTheme.bodySmall),
          ),
        ]),
      ),
    );
  }
}
