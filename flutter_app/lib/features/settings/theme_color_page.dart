import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme_color.dart';
import '../../l10n/tr.dart';
import '../../ui/components.dart';

/// 테마 색 고르기: 미리 보기를 넘기거나 아래 색을 눌러 보고, 단추를 눌러야 바뀐다.
class ThemeColorPage extends ConsumerStatefulWidget {
  const ThemeColorPage({super.key});

  @override
  ConsumerState<ThemeColorPage> createState() => _ThemeColorPageState();
}

class _ThemeColorPageState extends ConsumerState<ThemeColorPage> {
  late ThemeColor _shown = ref.read(themeColorProvider);
  late final _pages = PageController(initialPage: _shown.index);

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _show(int index) {
    final count = ThemeColor.values.length;
    // 멀리 있는 색으로 갈 때 사이의 색을 모두 지나가지 않게 바로 옮긴다.
    _pages.jumpToPage((index + count) % count);
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return Theme(
      data: _shown.theme(brightness),
      child: Builder(builder: (context) {
        final theme = Theme.of(context);
        return Scaffold(
          appBar: AppBar(title: Text(tr(context, '테마 색'))),
          body: Column(children: [
            Expanded(
              child: ListView(padding: const EdgeInsets.symmetric(vertical: 8), children: [
                Row(children: [
                  IconButton(tooltip: tr(context, '이전 색'), icon: const Icon(Icons.chevron_left), onPressed: () => _show(_shown.index - 1)),
                  Expanded(
                    child: Text(tr(context, _shown.title),
                        key: const Key('theme.name'), textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
                  ),
                  IconButton(tooltip: tr(context, '다음 색'), icon: const Icon(Icons.chevron_right), onPressed: () => _show(_shown.index + 1)),
                ]),
                SizedBox(
                  height: 290,
                  child: PageView(
                    controller: _pages,
                    onPageChanged: (i) => setState(() => _shown = ThemeColor.values[i]),
                    children: [
                      for (final c in ThemeColor.values) Theme(data: c.theme(brightness), child: const ExcludeSemantics(child: _Preview())),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Wrap(alignment: WrapAlignment.center, spacing: 4, runSpacing: 4, children: [
                    for (final c in ThemeColor.values) _swatch(context, c, brightness),
                  ]),
                ),
              ]),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const Key('theme.apply'),
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      ref.read(themeColorProvider.notifier).set(_shown);
                      Navigator.pop(context);
                    },
                    child: Text(tr(context, '이 색으로 바꾸기')),
                  ),
                ),
              ),
            ),
          ]),
        );
      }),
    );
  }

  Widget _swatch(BuildContext context, ThemeColor c, Brightness brightness) {
    final scheme = c.theme(brightness).colorScheme, selected = c == _shown;
    return Semantics(
      button: true,
      selected: selected,
      label: tr(context, c.title),
      child: InkResponse(
        key: ValueKey('theme.${c.name}'),
        radius: 26,
        onTap: () => _show(c.index),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: scheme.primary,
              shape: BoxShape.circle,
              border: selected ? Border.all(color: Theme.of(context).colorScheme.onSurface, width: 3) : null,
            ),
            child: selected ? Icon(Icons.check, color: scheme.onPrimary, size: 20) : null,
          ),
        ),
      ),
    );
  }
}

/// 입력 화면을 줄여 그린 그림(누를 수 없다).
class _Preview extends StatelessWidget {
  const _Preview();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    Widget row(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [
            SizedBox(width: 76, child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall)),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: BorderRadius.circular(6)),
                child: Text(value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(color: scheme.onPrimaryContainer)),
              ),
            ),
          ]),
        );
    Widget tab(String label, bool on) => Expanded(
          child: Container(
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(vertical: 7),
            color: on ? scheme.primary : null,
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge?.copyWith(color: on ? scheme.onPrimary : scheme.primary)),
          ),
        );
    return MediaQuery.withNoTextScaling(
      child: Center(
        child: Container(
          width: 300,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: scheme.surface,
            border: Border.all(color: scheme.outlineVariant),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(border: Border.all(color: scheme.primary), borderRadius: BorderRadius.circular(8)),
              child: Row(children: [tab(tr(context, '지출'), true), tab(tr(context, '수입'), false)]),
            ),
            const SizedBox(height: 8),
            row(tr(context, '날짜'), DateFormat.yMMMEd(localeOf(context)).format(DateTime.now())),
            row(tr(context, '금액'), '12,000'),
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              for (final icon in const [Icons.restaurant, Icons.directions_bus, Icons.local_cafe, Icons.shopping_basket])
                Icon(icon, color: scheme.primary, size: 24),
            ]),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(vertical: 9),
              decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(20)),
              child: Text(tr(context, '저장'), style: theme.textTheme.labelLarge?.copyWith(color: scheme.onPrimary)),
            ),
          ]),
        ),
      ),
    );
  }
}
