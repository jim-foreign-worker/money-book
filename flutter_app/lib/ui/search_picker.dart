import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/text_search.dart';
import '../l10n/tr.dart';

/// 고르기 목록의 한 줄.
class PickerOption {
  const PickerOption(this.value, this.label, {this.parent});

  /// 고르지 않음(선택·미분류)은 null.
  final String? value;
  final String label;

  /// 상위 분류의 이름(소분류일 때). 이 이름으로도 찾아진다.
  final String? parent;
}

/// 맞는 글자만 강조한 글.
Text matchedText(BuildContext context, String text, String query, {TextStyle? style}) {
  final m = findMatch(text, query);
  if (m == null) return Text(text, style: style, overflow: TextOverflow.ellipsis);
  return Text.rich(
    TextSpan(children: [
      TextSpan(text: text.substring(0, m.start)),
      TextSpan(
          text: text.substring(m.start, m.end),
          style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w700)),
      TextSpan(text: text.substring(m.end)),
    ]),
    style: style,
    overflow: TextOverflow.ellipsis,
  );
}

bool get _hasKeyboard => switch (defaultTargetPlatform) {
      TargetPlatform.macOS || TargetPlatform.windows || TargetPlatform.linux => true,
      _ => false,
    };

/// 눌러서 여는 고르기 칸: 목록 위의 검색 칸에 이름을 쳐서 찾는다. 자산·분류처럼 길어지는 목록에 쓴다.
class SearchPickerField extends StatelessWidget {
  const SearchPickerField({
    super.key,
    required this.title,
    required this.options,
    required this.value,
    required this.onChanged,
    this.hint,
    this.decoration = const InputDecoration(),
    this.style,
  });

  final String title;
  final List<PickerOption> options;
  final String? value;
  final ValueChanged<String?> onChanged;

  /// 고른 것이 없을 때(목록에 '고르지 않음' 줄이 없는 칸) 보여 줄 말.
  final String? hint;
  final InputDecoration decoration;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final current = options.where((o) => o.value == value).firstOrNull ?? (hint == null ? options.firstOrNull : null);
    return Semantics(
      button: true,
      child: InkWell(
        onTap: options.isEmpty ? null : () async {
          final picked = await showDialog<PickerOption>(
            context: context,
            builder: (_) => _SearchPickerDialog(title: title, options: options, value: current?.value),
          );
          if (picked != null) onChanged(picked.value);
        },
        child: InputDecorator(
          decoration: decoration.copyWith(suffixIcon: const Icon(Icons.arrow_drop_down)),
          child: Text(current?.label ?? hint ?? '', style: style, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
    );
  }
}

class _SearchPickerDialog extends StatefulWidget {
  const _SearchPickerDialog({required this.title, required this.options, required this.value});

  final String title;
  final List<PickerOption> options;
  final String? value;

  @override
  State<_SearchPickerDialog> createState() => _SearchPickerDialogState();
}

class _SearchPickerDialogState extends State<_SearchPickerDialog> {
  final _query = TextEditingController();
  late final ScrollController _scroll;
  late List<PickerOption> _shown = widget.options;

  /// 화살표로 고르는 중인 줄(Enter 로 정한다).
  late int _active = widget.options.indexWhere((o) => o.value == widget.value);

  double _rowHeight(BuildContext context) => MediaQuery.textScalerOf(context).scale(48).clamp(48, 96).toDouble();

  var _ready = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ready) return;
    _ready = true;
    // 지금 고른 줄이 보이는 자리에서 연다.
    _scroll = ScrollController(initialScrollOffset: ((_active - 3) * _rowHeight(context)).clamp(0, double.infinity).toDouble());
  }

  @override
  void dispose() {
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _search(String text) => setState(() {
        final query = text.trim();
        _shown = query.isEmpty
            ? widget.options
            : [
                for (final o in widget.options)
                  if (o.value != null && (findMatch(o.label, query) != null || (o.parent != null && findMatch(o.parent!, query) != null))) o,
              ];
        _active = query.isEmpty ? _shown.indexWhere((o) => o.value == widget.value) : (_shown.isEmpty ? -1 : 0);
        if (_scroll.hasClients) _scroll.jumpTo(0);
      });

  void _move(int by) {
    if (_shown.isEmpty) return;
    setState(() => _active = (_active + by).clamp(0, _shown.length - 1));
    if (!_scroll.hasClients) return;
    final h = _rowHeight(context), top = _active * h, view = _scroll.position;
    if (top < view.pixels) {
      _scroll.jumpTo(top);
    } else if (top + h > view.pixels + view.viewportDimension) {
      _scroll.jumpTo(top + h - view.viewportDimension);
    }
  }

  void _choose() {
    if (_active >= 0 && _active < _shown.length) Navigator.pop(context, _shown[_active]);
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        _move(1);
      case LogicalKeyboardKey.arrowUp:
        _move(-1);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), query = _query.text.trim();
    final height = _rowHeight(context);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440, maxHeight: 560),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
            child: Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onKeyEvent: _onKey,
              child: TextField(
                key: const Key('picker.search'),
                controller: _query,
                // 휴대폰에서는 키보드가 목록을 가리지 않게, 검색 칸을 눌렀을 때만 띄운다.
                autofocus: _hasKeyboard,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  hintText: '${widget.title} · ${tr(context, '검색')}',
                  prefixIcon: const Icon(Icons.search),
                  border: InputBorder.none,
                  suffixIcon: IconButton(
                    tooltip: tr(context, query.isEmpty ? '취소' : '입력한 글 지우기'),
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      if (_query.text.isEmpty) return Navigator.pop(context);
                      _query.clear();
                      _search('');
                    },
                  ),
                ),
                onChanged: _search,
                onSubmitted: (_) => _choose(),
              ),
            ),
          ),
          const Divider(height: 1),
          Flexible(
            child: _shown.isEmpty
                ? Padding(padding: const EdgeInsets.all(24), child: Text(tr(context, '찾는 이름이 없습니다')))
                : ListView.builder(
                    controller: _scroll,
                    shrinkWrap: true,
                    itemExtent: height,
                    itemCount: _shown.length,
                    itemBuilder: (context, i) {
                      final o = _shown[i];
                      return InkWell(
                        onTap: () => Navigator.pop(context, o),
                        child: Container(
                          color: i == _active ? theme.colorScheme.surfaceContainerHighest : null,
                          padding: EdgeInsetsDirectional.only(start: o.parent != null && query.isEmpty ? 40 : 20, end: 16),
                          child: Row(children: [
                            Expanded(child: matchedText(context, o.label, query, style: theme.textTheme.bodyLarge)),
                            if (o.parent != null && query.isNotEmpty)
                              Flexible(child: matchedText(context, o.parent!, query, style: theme.textTheme.bodySmall)),
                            if (o.value == widget.value) Icon(Icons.check, size: 20, color: theme.colorScheme.primary),
                          ]),
                        ),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}
