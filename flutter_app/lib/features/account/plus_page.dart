import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/plus.dart';
import '../../app/session.dart';
import '../../l10n/tr.dart';
import '../../services/billing.dart';
import '../../services/cloud.dart';
import '../../ui/components.dart';
import '../settings/settings_common.dart';
import 'login_page.dart';

/// 머니북 Plus: 지금 상태, 혜택, 스토어 구독(산 결과는 서버가 판단한다).
/// 앱 안에서는 스토어 결제만 보인다(쿠폰·웹 결제 안내는 스토어 규칙상 앱에 넣지 않는다).
class PlusPage extends ConsumerStatefulWidget {
  const PlusPage({super.key});

  @override
  ConsumerState<PlusPage> createState() => _PlusPageState();
}

class _PlusPageState extends ConsumerState<PlusPage> {
  Future<List<PlanOption>>? _plans;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(sessionProvider.select((s) => s.user));
    final status = ref.watch(plusStatusProvider);
    final billing = ref.watch(billingProvider);
    final isChild = ref.watch(myRoleProvider).value == 'child';
    final salesOpen = ref.watch(plusSalesOpenProvider);

    return Scaffold(
      appBar: AppBar(title: Text(tr(context, '머니북 Plus'))),
      body: SettingsBody(
        child: ListView(children: [
          if (user == null) ...[
            ListTile(
              key: const ValueKey('plus.login'),
              leading: const Icon(Icons.login),
              title: Text(tr(context, '로그인하면 머니북 Plus를 쓸 수 있습니다')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const LoginPage())),
            ),
          ] else
            switch (status) {
              AsyncData(:final value) => _statusTile(context, value),
              AsyncError() => ListTile(
                  leading: const Icon(Icons.cloud_off),
                  title: Text(tr(context, '상태를 불러오지 못했습니다')),
                  trailing: TextButton(onPressed: () => ref.invalidate(plusStatusProvider), child: Text(tr(context, '다시 시도'))),
                ),
              _ => const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
            },

          SectionHeader(tr(context, 'Plus 혜택')),
          ListTile(
            leading: const Icon(Icons.family_restroom),
            title: Text(tr(context, '가족과 함께 쓰기')),
            subtitle: Text(tr(context, '가족·연인·자녀를 초대해 한 가계부를 함께 씁니다')),
          ),
          // 첫 출시는 Plus 기능을 모두 무료로 연다(홈페이지 FAQ 와 같은 문장). 유료로 바꿀 때 이 안내도 바꾼다.
          SectionFooter(
            key: const ValueKey('plus.freeUntil'),
            tr(context, '머니북 Plus 기능(가족과 함께 쓰기 등)은 2027년 6월까지 무료입니다. 그 뒤 일부 기능이 유료 구독으로 바뀌면 미리 안내합니다.'),
          ),

          if (salesOpen && user != null && status.value?.premium == false) ...[
            SectionHeader(tr(context, '구독')),
            if (isChild)
              SectionFooter(tr(context, '자녀 계정에서는 구독할 수 없습니다'))
            else if (billing == null)
              SectionFooter(tr(context, '이 기기에서는 구독할 수 없습니다. 휴대폰 앱에서 구독해 주세요.'))
            else ...[
              _planList(context, billing),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    key: const ValueKey('plus.restore'),
                    onPressed: _busy ? null : () => _restore(billing),
                    child: Text(tr(context, '구매 복원')),
                  ),
                ),
              ),
              SectionFooter(tr(context,
                  '구독은 기간이 끝나기 24시간 전까지 해지하지 않으면 같은 값으로 자동 갱신되고, 스토어 계정으로 결제됩니다. 스토어 계정 설정에서 언제든 해지할 수 있습니다.')),
              _legalLinks(context),
            ],
          ],
        ]),
      ),
    );
  }

  Widget _statusTile(BuildContext context, PlusStatus s) {
    if (!s.premium) {
      return ListTile(
        key: const ValueKey('plus.free'),
        leading: const Icon(Icons.star_outline),
        title: Text(tr(context, '무료로 쓰고 있습니다')),
      );
    }
    final until = s.lifetime || s.until == null
        ? tr(context, '평생 이용')
        : tr(context, '%@까지', [DateFormat.yMMMd(localeOf(context)).format(s.until!)]);
    final own = _ownStore(s.store);
    return Column(children: [
      ListTile(
        key: const ValueKey('plus.active'),
        leading: Icon(Icons.star, color: Theme.of(context).colorScheme.primary),
        title: Text(tr(context, '머니북 Plus를 쓰고 있습니다')),
        subtitle: Text(until),
      ),
      if (s.store != null && !s.lifetime)
        own
            ? ListTile(
                key: const ValueKey('plus.manage'),
                leading: const Icon(Icons.manage_accounts_outlined),
                title: Text(tr(context, '구독 관리')),
                trailing: const Icon(Icons.open_in_new),
                onTap: _manage,
              )
            : SectionFooter(tr(context, '구독은 산 곳(%@)에서 관리합니다', [storeName(s.store!)])),
    ]);
  }

  Widget _planList(BuildContext context, Billing billing) {
    final plans = _plans ??= billing.plans();
    return FutureBuilder<List<PlanOption>>(
      future: plans,
      builder: (context, snap) {
        if (snap.hasError) {
          return ListTile(
            leading: const Icon(Icons.cloud_off),
            title: Text(tr(context, snap.error is CloudException ? (snap.error! as CloudException).message : '스토어와 연결하지 못했습니다. 잠시 뒤 다시 해 주세요')),
            trailing: TextButton(onPressed: () => setState(() => _plans = null), child: Text(tr(context, '다시 시도'))),
          );
        }
        if (!snap.hasData) return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
        if (snap.data!.isEmpty) return SectionFooter(tr(context, '지금은 살 수 있는 상품이 없습니다'));
        return Column(children: [
          for (final plan in snap.data!)
            ListTile(
              key: ValueKey('plus.plan.${plan.id}'),
              leading: const Icon(Icons.workspace_premium_outlined),
              title: Text(tr(context, switch (plan.period) {
                PlanPeriod.monthly => '1개월 구독',
                PlanPeriod.annual => '1년 구독',
                PlanPeriod.lifetime => '평생 이용권',
                PlanPeriod.other => '머니북 Plus',
              })),
              trailing: FilledButton(onPressed: _busy ? null : () => _buy(billing, plan), child: Text(plan.price)),
            ),
        ]);
      },
    );
  }

  Widget _legalLinks(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Wrap(spacing: 4, children: [
          TextButton(onPressed: () => _openLegal('terms'), child: Text(tr(context, '이용약관'))),
          TextButton(onPressed: () => _openLegal('privacy'), child: Text(tr(context, '개인정보처리방침'))),
        ]),
      );

  Future<void> _buy(Billing billing, PlanOption plan) async {
    setState(() => _busy = true);
    try {
      final result = await billing.buy(plan);
      if (!mounted) return;
      switch (result) {
        case BuyResult.cancelled:
          break;
        case BuyResult.pending:
          showMessage(context, tr(context, '결제가 승인되면 머니북 Plus가 켜집니다'));
        case BuyResult.purchased:
          await _afterStorePurchase('구매했습니다. 곧 머니북 Plus가 켜집니다');
      }
    } on CloudException catch (e) {
      if (mounted) showMessage(context, tr(context, e.message));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore(Billing billing) async {
    setState(() => _busy = true);
    try {
      await billing.restore();
      await _afterStorePurchase('구매 내역을 다시 확인했습니다');
    } on CloudException catch (e) {
      if (mounted) showMessage(context, tr(context, e.message));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 스토어 → RevenueCat → 웹훅 → 서버까지 몇 초 걸린다. 그동안 서버에 다시 묻는다.
  Future<void> _afterStorePurchase(String pendingMessage) async {
    final cloud = ref.read(cloudProvider);
    final on = cloud != null && await waitForPlus(cloud);
    if (!mounted) return;
    ref.invalidate(plusStatusProvider);
    ref.invalidate(noAdsProvider);
    if (!on) showMessage(context, tr(context, pendingMessage));
  }

  Future<void> _manage() async {
    final billing = ref.read(billingProvider);
    String? url;
    try {
      url = await billing?.managementUrl();
    } on CloudException catch (_) {}
    url ??= Platform.isAndroid ? 'https://play.google.com/store/account/subscriptions' : 'https://apps.apple.com/account/subscriptions';
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  void _openLegal(String page) {
    final lang = Localizations.localeOf(context).languageCode;
    // 중국어·일본어·태국어 약관은 아직 영어판.
    final prefix = switch (lang) { 'ko' => '', 'vi' => '/vi', _ => '/en' };
    launchUrl(Uri.parse('https://moneybookplus.com$prefix/$page/'), mode: LaunchMode.externalApplication);
  }
}

/// 이 기기의 스토어에서 산 구독인가(다른 스토어 구독은 거기서만 해지할 수 있다).
bool _ownStore(String? store) => switch (store) {
      'app_store' || 'mac_app_store' => Platform.isIOS || Platform.isMacOS,
      'play_store' => Platform.isAndroid,
      _ => false,
    };

String storeName(String store) => switch (store) {
      'app_store' => 'App Store',
      'mac_app_store' => 'Mac App Store',
      'play_store' => 'Google Play',
      'stripe' || 'rc_billing' => 'moneybookplus.com',
      _ => store,
    };
