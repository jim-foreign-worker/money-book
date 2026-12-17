import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/tr.dart';
import '../services/house_ads.dart';
import 'ad_banner.dart';

/// 광고 내용(앱을 켤 때 한 번 읽는다).
final houseAdsProvider = FutureProvider<Map<String, dynamic>>((ref) => HouseAds.load());

/// PC 앱(Mac·Windows)의 자체 광고 칸. 휴대폰 배너(AdBanner)와 같은 자리·높이.
/// 앱을 켤 때마다 광고 하나를 골라 그대로 둔다(화면을 바꿀 때마다 바뀌면 산만하다).
class HouseAdBanner extends ConsumerStatefulWidget {
  const HouseAdBanner({super.key});

  @override
  ConsumerState<HouseAdBanner> createState() => _HouseAdBannerState();
}

class _HouseAdBannerState extends ConsumerState<HouseAdBanner> {
  HouseAd? _ad;
  bool _picked = false;

  @override
  Widget build(BuildContext context) {
    final doc = ref.watch(houseAdsProvider);
    final lang = Localizations.localeOf(context).languageCode;
    if (!_picked && (doc.hasValue || doc.hasError)) {
      _picked = true;
      _ad = doc.hasValue ? HouseAds.pick(doc.value!, lang) : null;
    }
    // 아직 읽는 중이면 자리만 잡는다. 보일 광고가 없으면 자리를 거둔다.
    if (!_picked) return AdBanner.placeholder(context);
    final ad = _ad;
    if (ad == null) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Material(
      color: scheme.surfaceContainerLow,
      child: InkWell(
        onTap: () => _open(ad),
        child: SizedBox(
          height: AdBanner.slotHeight,
          width: double.infinity,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      border: Border.all(color: scheme.outline),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(tr(context, '광고'), style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(ad.text, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodyMedium),
                  ),
                  const SizedBox(width: 12),
                  FilledButton.tonal(onPressed: () => _open(ad), child: Text(ad.cta)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // 노출·클릭 수는 아직 앱 통계에 넣지 않는다(서버가 정해진 이벤트만 받는다). 클릭은 링크의 utm 값으로 홈페이지에서 센다.
  void _open(HouseAd ad) {
    launchUrl(ad.url, mode: LaunchMode.externalApplication);
  }
}
