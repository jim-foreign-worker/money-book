import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:material_ui/material_ui.dart';

import '../services/ads.dart';

/// 하단 탭 위에 붙는 배너(320×50).
/// 광고를 받기 전에도 자리를 먼저 잡아 둔다. 늦게 뜬 광고가 입력줄을 밀어 올리면
/// 입력줄을 누르려던 손가락이 광고를 누른다(사용자 불편·AdMob 무효 클릭 정책). 받지 못하면 자리를 거둔다.
class AdBanner extends StatefulWidget {
  const AdBanner({super.key, required this.unitId});
  final String unitId;

  /// 배너 자리 높이(AdSize.banner).
  static const double slotHeight = 50;

  /// 광고를 보일지 아직 모를 때(광고 없음 여부를 불러오는 중) 미리 잡아 두는 빈 자리.
  static Widget placeholder(BuildContext context) => _slot(context, null);

  static Widget _slot(BuildContext context, Widget? child) => ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        child: SizedBox(height: slotHeight, width: double.infinity, child: Center(child: child)),
      );

  @override
  State<AdBanner> createState() => _AdBannerState();
}

class _AdBannerState extends State<AdBanner> {
  BannerAd? _ad;
  bool _loaded = false;
  bool _gone = false; // 광고를 받지 못했거나 요청할 수 없다: 자리를 거둔다.

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!await Ads.instance.ready()) {
      if (mounted) setState(() => _gone = true);
      return;
    }
    if (!mounted) return;
    final ad = BannerAd(
      adUnitId: widget.unitId,
      size: AdSize.banner,
      request: Ads.request,
      listener: BannerAdListener(
        onAdLoaded: (_) {
          if (mounted) setState(() => _loaded = true);
        },
        onAdFailedToLoad: (ad, _) {
          ad.dispose();
          if (mounted) setState(() => _gone = true);
        },
      ),
    );
    setState(() => _ad = ad);
    await ad.load();
  }

  @override
  void dispose() {
    _ad?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_gone) return const SizedBox.shrink();
    final ad = _ad;
    return AdBanner._slot(
      context,
      ad == null || !_loaded ? null : SizedBox(width: ad.size.width.toDouble(), height: ad.size.height.toDouble(), child: AdWidget(ad: ad)),
    );
  }
}
