import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/session.dart';
import '../../l10n/tr.dart';
import '../../services/analytics.dart';
import '../../services/cloud.dart';
import '../../services/legal_links.dart';
import '../../ui/google_logo.dart';

/// 로그인·가입(처음이면 가입). 이메일 코드(또는 메일의 링크), Google, Apple.
/// 만 14세 미만은 부모에게 받은 자녀 초대 코드가 있어야 가입할 수 있다(법정대리인 동의).
/// 약관 동의는 새로 가입할 때만 받는다: 이메일은 먼저 로그인 전용으로 코드를 청하고,
/// 가입한 계정이 없다고 하면 그때 동의 칸을 보여 준다.
class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key, this.firstRun = false});

  /// 첫 실행: '로그인 없이 쓰기'를 보여 준다. 아니면(설정에서 열었으면) 로그인되면 닫는다.
  final bool firstRun;

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _invite = TextEditingController();
  bool _agreed = false;
  bool _childMode = false;
  bool _childInviteOk = false;
  /// 이 이메일로 가입한 계정이 없다(새 가입이라 약관 동의가 필요하다).
  bool _newAccount = false;
  bool _codeSent = false;
  bool _busy = false;
  String? _error;

  /// 같은 이메일로 다시 보내려면 기다려야 하는 시간(서버 auth.email.max_frequency 와 같다).
  static const _resendWait = Duration(seconds: 60);
  String? _sentTo;
  DateTime? _resendAt;
  Timer? _resendTimer;
  /// 다시 보낸 뒤: 예전 메일의 코드를 넣지 않게 안내한다.
  bool _resent = false;

  @override
  void initState() {
    super.initState();
    // 이 화면에서 로그인하는 사람이 자녀 계정일 수 있다: 역할을 알 때까지 보내지 않는다(HomeShell 이 풀어 준다).
    Analytics.instance.hold();
    if (widget.firstRun) Analytics.instance.track('login_shown');
  }

  @override
  void deactivate() {
    // 로그인하지 않고 닫았다면 기다릴 역할이 없다(dispose 에서는 ref 를 읽을 수 없다).
    if (ref.read(sessionProvider).user == null) Analytics.instance.release();
    super.deactivate();
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    _email.dispose();
    _code.dispose();
    _invite.dispose();
    super.dispose();
  }

  bool get _needsConsent => _childMode || _newAccount;

  /// 이메일 코드 보내기: 이미 가입한 계정이면 동의 없이, 새 가입이면 동의(자녀는 초대 코드까지) 뒤에.
  bool get _canSendCode => !_needsConsent || (_agreed && (!_childMode || _childInviteOk));

  /// Google·Apple: 계정이 있는지 미리 알 수 없어 성인은 버튼 아래 고지로 갈음하고, 자녀는 동의·초대 코드가 먼저다.
  bool get _canUseProvider => !_childMode || (_agreed && _childInviteOk);

  Future<void> _run(Future<void> Function() action, {String? stage}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on CloudException catch (e) {
      if (stage != null) Analytics.instance.track('login_failed', {'stage': stage});
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  CloudService get _cloud => ref.read(cloudProvider)!;

  /// 지금 이메일로 다시 보낼 수 있을 때까지 남은 초. 시각으로 재서, 메일 앱에 다녀와도 맞는다.
  int get _waitSeconds {
    final at = _resendAt;
    if (at == null || _email.text.trim() != _sentTo) return 0;
    final left = at.difference(clock.now()).inMilliseconds;
    return left <= 0 ? 0 : (left / 1000).ceil();
  }

  void _startResendWait(String email) {
    _sentTo = email;
    _resendAt = clock.now().add(_resendWait);
    _resendTimer?.cancel();
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!clock.now().isBefore(_resendAt!)) timer.cancel();
      setState(() {});
    });
  }

  Future<void> _sendCode() => _run(stage: 'send', () async {
        final email = _email.text.trim();
        if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) throw const CloudException('이메일 주소를 확인해 주세요');
        _choose('email');
        final sent = await _cloud.sendEmailCode(email, allowSignUp: _needsConsent);
        if (sent) Analytics.instance.track('email_code_sent');
        if (!mounted) return;
        setState(() {
          if (sent) {
            _resent = _codeSent;
            _codeSent = true;
            _code.clear();
            _startResendWait(email);
          } else {
            _codeSent = false;
            _newAccount = true;
            _agreed = false;
          }
        });
        // 새로 나온 동의 칸이 키보드에 가리지 않게.
        if (!sent) FocusManager.instance.primaryFocus?.unfocus();
      });

  Future<void> _verify() => _run(stage: 'verify', () => _cloud.verifyEmailCode(_email.text, _code.text));

  Future<void> _provider(SignInProvider provider) => _run(stage: provider.name, () {
        _choose(provider.name);
        return _cloud.signInWith(provider);
      });

  /// 로그인 방법을 고른 것(첫 실행 퍼널). 같은 방법을 여러 번 눌러도 한 번만.
  void _choose(String method) {
    if (Analytics.instance.loginMethod == method) return;
    Analytics.instance.loginMethod = method;
    Analytics.instance.track('login_choice', {'method': method});
  }

  Future<void> _checkInvite() => _run(() async {
        if (_invite.text.trim().isEmpty) return;
        final info = await _cloud.inviteInfo(_invite.text);
        if (!info.valid) throw const CloudException('초대 코드가 맞지 않거나 기간이 지났습니다');
        if (!info.child) throw const CloudException('자녀 초대 코드가 아닙니다. 부모님께 자녀 초대 코드를 받아 주세요');
        await ref.read(sessionProvider.notifier).setPendingInvite(_invite.text.trim());
        if (mounted) setState(() => _childInviteOk = true);
      });

  void _setChildMode(bool child) => setState(() {
        Analytics.instance.child = child; // 자녀 가입은 통계를 보내지 않는다
        _childMode = child;
        _childInviteOk = false;
        _agreed = false;
        _error = null;
        ref.read(sessionProvider.notifier).setPendingInvite(null);
      });

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (!widget.firstRun) {
      ref.listen(sessionProvider, (_, next) {
        if (next.user != null && Navigator.of(context).canPop()) Navigator.of(context).pop();
      });
    }
    final cloud = ref.watch(cloudProvider)!;
    final theme = Theme.of(context);
    final error = _error ?? session.message;
    final wait = _waitSeconds;
    final canSend = _canSendCode && !_busy && wait == 0;
    final canProvider = _canUseProvider && !_busy;

    return Scaffold(
      appBar: widget.firstRun ? null : AppBar(title: Text(tr(context, '로그인'))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: ListView(padding: const EdgeInsets.all(24), shrinkWrap: true, children: [
              if (widget.firstRun) ...[
                Text(tr(context, '머니북'), style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
              ],
              Text(tr(context, '로그인하면 여러 기기에서 같은 가계부를 쓰고, 가족과 함께 쓸 수 있습니다. 처음이면 자동으로 가입됩니다.'),
                  style: theme.textTheme.bodyMedium),
              const SizedBox(height: 20),

              if (_childMode) ...[
                Text(tr(context, '만 14세 미만은 부모님이 보낸 자녀 초대 코드로 가입합니다.'), style: theme.textTheme.bodyMedium),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('login.invite'),
                      controller: _invite,
                      enabled: !_childInviteOk,
                      decoration: InputDecoration(labelText: tr(context, '자녀 초대 코드'), border: const OutlineInputBorder()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _childInviteOk
                      ? const Icon(Icons.check_circle, color: Colors.green)
                      : FilledButton.tonal(onPressed: _busy ? null : _checkInvite, child: Text(tr(context, '확인'))),
                ]),
                const SizedBox(height: 8),
              ],

              if (_childMode) ...[
                _consentBox(context),
                const SizedBox(height: 8),
              ],

              if (cloud.supportsProviderSignIn) ...[
                // 그 기기에서 많이 쓰는 계정을 먼저: Android 는 Google, 나머지는 Apple.
                for (final provider in theme.platform == TargetPlatform.android
                    ? const [SignInProvider.google, SignInProvider.apple]
                    : const [SignInProvider.apple, SignInProvider.google])
                  if (provider == SignInProvider.google)
                    _providerButton(context, const GoogleLogo(), 'Google로 계속하기', canProvider ? () => _provider(provider) : null)
                  else if (cloud.supportsApple)
                    _providerButton(context, const Icon(Icons.apple, size: 24), 'Apple로 계속하기', canProvider ? () => _provider(provider) : null),
                if (!_childMode) ...[
                  Text(tr(context, '처음이면 계속할 때 만 14세 이상이며 이용약관과 개인정보처리방침에 동의하는 것으로 합니다.'),
                      style: theme.textTheme.bodySmall),
                  _termsLinks(context),
                ],
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(children: [
                    const Expanded(child: Divider()),
                    Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text(tr(context, '또는'))),
                    const Expanded(child: Divider()),
                  ]),
                ),
              ],

              TextField(
                key: const ValueKey('login.email'),
                controller: _email,
                enabled: !_codeSent,
                // 이메일을 바꾸면 새 가입인지 다시 알아본다.
                onChanged: (_) => setState(() => _newAccount = false),
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                decoration: InputDecoration(labelText: tr(context, '이메일'), border: const OutlineInputBorder()),
              ),
              const SizedBox(height: 8),
              if (!_codeSent) ...[
                if (_newAccount && !_childMode) ...[
                  Text(tr(context, '이 이메일로 가입한 계정이 없습니다. 약관에 동의하면 가입 코드를 보내 드립니다.'),
                      style: theme.textTheme.bodyMedium),
                  _consentBox(context),
                ],
                FilledButton(
                  key: const ValueKey('login.sendCode'),
                  onPressed: canSend ? _sendCode : null,
                  child: Text(wait > 0
                      ? tr(context, '코드 다시 보내기 (%lld초)', [wait])
                      : tr(context, _needsConsent ? '동의하고 가입 코드 받기' : '이메일로 로그인 코드 받기')),
                ),
              ] else ...[
                Text(tr(context, '메일로 보낸 6자리 코드를 넣어 주세요. 메일의 링크를 눌러도 로그인됩니다.'), style: theme.textTheme.bodySmall),
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('login.code'),
                  controller: _code,
                  keyboardType: TextInputType.number,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  decoration: InputDecoration(labelText: tr(context, '로그인 코드'), border: const OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                FilledButton(key: const ValueKey('login.verify'), onPressed: _busy ? null : _verify, child: Text(tr(context, '로그인'))),
                if (_resent)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(tr(context, '새 코드를 보냈습니다. 가장 최근에 받은 메일의 코드를 넣어 주세요.'),
                        style: theme.textTheme.bodySmall),
                  ),
                TextButton(
                  key: const ValueKey('login.resend'),
                  onPressed: canSend ? _sendCode : null,
                  child: Text(wait > 0 ? tr(context, '코드 다시 보내기 (%lld초)', [wait]) : tr(context, '코드 다시 보내기')),
                ),
                TextButton(
                  key: const ValueKey('login.otherEmail'),
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                            _codeSent = false;
                            _resent = false;
                            _error = null;
                          }),
                  child: Text(tr(context, '다른 이메일 쓰기')),
                ),
              ],

              if (_busy) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(tr(context, error), style: TextStyle(color: theme.colorScheme.error)),
                ),

              const SizedBox(height: 16),
              TextButton(
                key: const ValueKey('login.childMode'),
                onPressed: _busy ? null : () => _setChildMode(!_childMode),
                child: Text(tr(context, _childMode ? '만 14세 이상이에요' : '만 14세 미만인가요?')),
              ),
              if (widget.firstRun)
                TextButton(
                  key: const ValueKey('login.skip'),
                  onPressed: _busy
                      ? null
                      : () {
                          Analytics.instance.track('login_choice', {'method': 'skip'});
                          ref.read(sessionProvider.notifier).skipLogin();
                        },
                  child: Text(tr(context, '로그인 없이 이 기기에서만 쓰기')),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _consentBox(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CheckboxListTile(
          key: const ValueKey('login.agree'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _agreed,
          onChanged: (v) => setState(() => _agreed = v ?? false),
          title: Text(tr(context,
              _childMode ? '부모님과 함께 이용약관과 개인정보처리방침을 읽고 동의합니다' : '만 14세 이상이며, 이용약관과 개인정보처리방침에 동의합니다')),
        ),
        _termsLinks(context),
      ]);

  Widget _termsLinks(BuildContext context) => Wrap(spacing: 4, children: [
        TextButton(onPressed: () => openLegal(Localizations.localeOf(context).languageCode, LegalPage.terms), child: Text(tr(context, '이용약관'))),
        TextButton(onPressed: () => openLegal(Localizations.localeOf(context).languageCode, LegalPage.privacy), child: Text(tr(context, '개인정보처리방침'))),
      ]);

  Widget _providerButton(BuildContext context, Widget logo, String key, VoidCallback? onPressed) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: OutlinedButton.icon(
          onPressed: onPressed,
          // 두 로고의 폭을 맞춰 글자가 같은 자리에서 시작하게 한다.
          icon: Opacity(opacity: onPressed == null ? 0.4 : 1, child: SizedBox.square(dimension: 24, child: Center(child: logo))),
          label: Text(tr(context, key)),
          // 로고는 상표 색 그대로, 글자는 본문 색(앱 강조색을 입히지 않는다).
          style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              foregroundColor: Theme.of(context).colorScheme.onSurface,
              iconColor: Theme.of(context).colorScheme.onSurface),
        ),
      );
}
