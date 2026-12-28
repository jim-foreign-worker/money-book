import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/tr.dart';
import 'search_picker.dart' show matchedText;

/// 치는 동안 전에 쓴 말을 칸 바로 위에 띄워 고르게 하는 글자 칸.
/// Enter 는 친 그대로 둔다. 화살표로 목록에 들어간 뒤의 Enter 만 고른 것으로 본다.
class SuggestField<T extends Object> extends StatefulWidget {
  const SuggestField({
    super.key,
    this.fieldKey,
    required this.controller,
    required this.optionsFor,
    required this.labelOf,
    required this.onChanged,
    this.detailOf,
    this.style,
    this.decoration = const InputDecoration(),
  });

  final Key? fieldKey;
  final TextEditingController controller;
  final List<T> Function(String text) optionsFor;
  final String Function(T) labelOf;

  /// 오른쪽에 작게 붙이는 말(분류 이름 등).
  final String? Function(T)? detailOf;

  /// 친 것이든 고른 것이든 글이 바뀐 뒤에 부른다.
  final ValueChanged<String> onChanged;
  final TextStyle? style;
  final InputDecoration decoration;

  @override
  State<SuggestField<T>> createState() => _SuggestFieldState<T>();
}

class _SuggestFieldState<T extends Object> extends State<SuggestField<T>> {
  final _focus = FocusNode();
  final _link = LayerLink();
  final _portal = OverlayPortalController();
  List<T> _options = const [];
  int _active = -1;
  bool _below = false;

  double get _rowHeight => MediaQuery.textScalerOf(context).scale(44).clamp(44, 88).toDouble();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _close();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _close() {
    if (_options.isEmpty && !_portal.isShowing) return;
    setState(() {
      _options = const [];
      _active = -1;
    });
    _portal.hide();
  }

  void _typed(String text) {
    widget.onChanged(text);
    final found = text.trim().isEmpty ? <T>[] : widget.optionsFor(text);
    if (found.isEmpty) return _close();
    // 보통은 키보드에 가리지 않게 위로 띄운다. 위에 자리가 없으면 아래로.
    final box = context.findRenderObject() as RenderBox?;
    final top = box == null || !box.hasSize ? double.infinity : box.localToGlobal(Offset.zero).dy;
    setState(() {
      _options = found;
      _active = -1;
      _below = top - MediaQuery.viewPaddingOf(context).top < found.length * _rowHeight + 8;
    });
    _portal.show();
  }

  void _pick(T option) {
    final text = widget.labelOf(option);
    widget.controller.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
    HapticFeedback.selectionClick();
    _close();
    widget.onChanged(text);
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent || _options.isEmpty) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        setState(() => _active = (_active + 1) % _options.length);
      case LogicalKeyboardKey.arrowUp:
        setState(() => _active = _active <= 0 ? _options.length - 1 : _active - 1);
      case LogicalKeyboardKey.escape:
        _close();
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter when _active >= 0:
        _pick(_options[_active]);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Widget _list(BuildContext context, double width) {
    final theme = Theme.of(context);
    return Positioned(
      left: 0,
      top: 0,
      width: width,
      child: CompositedTransformFollower(
        link: _link,
        showWhenUnlinked: false,
        targetAnchor: _below ? Alignment.bottomLeft : Alignment.topLeft,
        followerAnchor: _below ? Alignment.topLeft : Alignment.bottomLeft,
        child: TextFieldTapRegion(
          child: Material(
            elevation: 6,
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final (i, o) in _options.indexed)
                InkWell(
                  canRequestFocus: false,
                  onTap: () => _pick(o),
                  child: Container(
                    height: _rowHeight,
                    color: i == _active ? theme.colorScheme.surfaceContainerHighest : null,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(children: [
                      Expanded(child: matchedText(context, widget.labelOf(o), widget.controller.text, style: theme.textTheme.bodyLarge)),
                      if (widget.detailOf?.call(o) case final detail?)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(start: 12),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: width * 0.4),
                            child: Text(detail,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                          ),
                        ),
                    ]),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => OverlayPortal(
          controller: _portal,
          overlayChildBuilder: (context) => _list(context, box.maxWidth),
          child: CompositedTransformTarget(
            link: _link,
            child: Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onKeyEvent: _onKey,
              child: ListenableBuilder(
                listenable: Listenable.merge([widget.controller, _focus]),
                builder: (context, _) => TextField(
                  key: widget.fieldKey,
                  controller: widget.controller,
                  focusNode: _focus,
                  style: widget.style,
                  decoration: widget.decoration.copyWith(
                    suffixIcon: _focus.hasFocus && widget.controller.text.isNotEmpty
                        ? IconButton(
                            tooltip: tr(context, '입력한 글 지우기'),
                            icon: const Icon(Icons.cancel, size: 20),
                            onPressed: () {
                              widget.controller.clear();
                              _typed('');
                            },
                          )
                        : null,
                  ),
                  onChanged: _typed,
                ),
              ),
            ),
          ),
        ),
      );
}
