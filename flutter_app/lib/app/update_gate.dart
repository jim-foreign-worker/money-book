import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/tr.dart';
import '../services/app_update.dart';
import '../services/mac_updater.dart';

/// 모든 화면 위에 새 버전 안내를 띄운다(로그인 전 화면 포함). 켤 때와 앱으로 돌아올 때 확인한다.
/// 안내는 닫을 수 있고, 강제 업데이트는 닫을 수 없다.
class UpdateGate extends StatefulWidget {
  const UpdateGate({super.key, required this.child, this.check = AppUpdate.check, this.open});

  final Widget child;
  final Future<AppUpdate?> Function() check;

  /// 스토어 열기(테스트에서 바꾼다). 열었으면 true.
  final Future<bool> Function(Uri url)? open;

  @override
  State<UpdateGate> createState() => _UpdateGateState();
}

class _UpdateGateState extends State<UpdateGate> with WidgetsBindingObserver {
  AppUpdate? _update;
  DateTime? _checkedAt;
  bool _openFailed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_check());
  }

  Future<void> _check() async {
    // 한 시간에 한 번. 막혀 있을 때는 돌아올 때마다 다시 본다(강제를 풀면 바로 풀리게).
    final last = _checkedAt, now = DateTime.now();
    if (_update?.required != true && last != null && now.difference(last) < const Duration(hours: 1)) return;
    _checkedAt = now;
    final found = await widget.check();
    if (!mounted) return;
    if (found?.required == true) FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _update = found);
  }

  Future<void> _open(AppUpdate update) async {
    var opened = false;
    try {
      if (widget.open case final open?) {
        opened = await open(update.url);
      } else if (await MacUpdater.enabled()) {
        await MacUpdater.check();
        opened = true;
      } else {
        opened = await launchUrl(update.url, mode: LaunchMode.externalApplication);
      }
    } catch (_) {
      // 아래에서 알린다.
    }
    if (mounted) setState(() => _openFailed = !opened);
  }

  void _dismiss(AppUpdate update) {
    unawaited(AppUpdate.dismiss(update.latest));
    setState(() => _update = null);
  }

  @override
  Widget build(BuildContext context) {
    final update = _update;
    final blocked = update?.required == true;
    return Stack(children: [
      ExcludeFocus(excluding: blocked, child: ExcludeSemantics(excluding: blocked, child: widget.child)),
      if (update != null) ...[
        ModalBarrier(
          key: const Key('update.barrier'),
          color: blocked ? Theme.of(context).colorScheme.surface : Colors.black54,
          dismissible: false,
        ),
        Center(child: _panel(context, update)),
      ],
    ]);
  }

  Widget _panel(BuildContext context, AppUpdate update) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Material(
            color: update.required ? theme.colorScheme.surface : theme.colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(28),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Icon(Icons.system_update, size: 40, color: theme.colorScheme.primary),
                const SizedBox(height: 16),
                Text(tr(context, update.required ? '업데이트가 필요합니다' : '새 버전이 나왔습니다'),
                    textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
                const SizedBox(height: 12),
                Text(
                  update.required
                      ? tr(context, '이 버전은 더 이상 쓸 수 없습니다. %@ 버전으로 업데이트하면 이어서 쓸 수 있고, 기록은 그대로 남아 있습니다.', [update.latest])
                      : tr(context, '%@ 버전으로 업데이트할 수 있습니다.', [update.latest]),
                  textAlign: TextAlign.center,
                ),
                if (_openFailed) ...[
                  const SizedBox(height: 12),
                  Text(tr(context, '스토어를 열지 못했습니다. 스토어에서 머니북 플러스를 찾아 업데이트해 주세요.'),
                      textAlign: TextAlign.center, style: TextStyle(color: theme.colorScheme.error)),
                ],
                const SizedBox(height: 24),
                FilledButton(
                    key: const Key('update.open'), onPressed: () => _open(update), child: Text(tr(context, '업데이트'))),
                if (!update.required)
                  TextButton(
                      key: const Key('update.later'), onPressed: () => _dismiss(update), child: Text(tr(context, '나중에'))),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
