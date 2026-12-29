import 'package:flutter/material.dart';

import '../look/look.dart';
import '../look/press.dart';
import '../look/touch.dart';
import '../tv/axr_mark.dart';
import 'web_address.dart';
import 'web_pane.dart';

/// Верхняя строка: закрыть браузер, адрес или поиск, меню.
class WebAddressBar extends StatefulWidget {
  const WebAddressBar({
    required this.pane,
    required this.isStart,
    required this.onClose,
    required this.onGo,
    required this.onMenu,
    super.key,
  });

  final WebPane pane;
  final bool isStart;
  final VoidCallback onClose, onMenu;
  final ValueChanged<String> onGo;

  @override
  State<WebAddressBar> createState() => _WebAddressBarState();
}

class _WebAddressBarState extends State<WebAddressBar> {
  final _text = TextEditingController();
  late final _focus = FocusNode()..addListener(_focused);

  String get _url => widget.isStart ? '' : widget.pane.url;

  void _focused() {
    if (_focus.hasFocus) {
      _text
        ..text = _url
        ..selection = TextSelection(baseOffset: 0, extentOffset: _url.length);
    }
    setState(() {});
  }

  void _go(String text) {
    _focus.unfocus();
    if (text.trim().isNotEmpty) widget.onGo(text.trim());
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), pane = widget.pane, isTyping = _focus.hasFocus;
    if (!isTyping) _text.text = WebAddress.site(_url);
    return SizedBox(
      height: 52,
      child: Row(
        children: [
          IconPress(Icons.close, label: 'Закрыть браузер', color: look.primary, size: 24, onTap: widget.onClose),
          Expanded(
            child: Container(
              height: 38,
              padding: const EdgeInsets.only(left: 12),
              decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(19)),
              child: Row(
                spacing: 8,
                children: [
                  if (!isTyping)
                    Icon(
                      _url.isEmpty
                          ? Icons.search
                          : WebAddress.isSafe(_url)
                          ? Icons.lock_outline
                          : Icons.lock_open,
                      size: 16,
                      color: _url.isEmpty || WebAddress.isSafe(_url) ? look.secondary : const Color(0xFFFF9F0A),
                    ),
                  Expanded(
                    child: TextField(
                      controller: _text,
                      focusNode: _focus,
                      autocorrect: false,
                      keyboardType: TextInputType.webSearch,
                      textInputAction: TextInputAction.go,
                      onSubmitted: _go,
                      style: TextStyle(fontSize: 15, color: look.primary),
                      decoration: InputDecoration(
                        hintText: 'Адрес сайта или поиск',
                        hintStyle: TextStyle(color: look.secondary),
                        border: InputBorder.none,
                        isDense: true,
                      ),
                    ),
                  ),
                  if (isTyping)
                    IconPress(
                      Icons.cancel,
                      label: 'Стереть',
                      color: look.secondary,
                      size: 18,
                      side: 38,
                      onTap: _text.clear,
                    )
                  else if (_url.isNotEmpty)
                    IconPress(
                      pane.isLoading ? Icons.close : Icons.refresh,
                      label: pane.isLoading ? 'Остановить' : 'Обновить',
                      color: look.primary,
                      size: 20,
                      side: 38,
                      onTap: pane.isLoading ? pane.stop : pane.reload,
                    ),
                ],
              ),
            ),
          ),
          IconPress(Icons.more_vert, label: 'Меню браузера', color: look.primary, size: 24, onTap: widget.onMenu),
        ],
      ),
    );
  }
}

/// Нижняя строка: назад, вперёд, начальная страница, закладка. На странице играет видео — ещё и на телевизор.
class WebTools extends StatelessWidget {
  const WebTools({
    required this.pane,
    required this.isStart,
    required this.isMarked,
    required this.onHome,
    required this.onMark,
    this.onTv,
    super.key,
  });

  static const height = 46.0;

  final WebPane pane;
  final bool isStart, isMarked;
  final VoidCallback onHome, onMark;
  final VoidCallback? onTv;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    Widget tool(IconData icon, String label, VoidCallback? action, {bool isOn = false}) => IconPress(
      icon,
      label: label,
      size: 25,
      onTap: action,
      color: isOn
          ? look.accent
          : action == null
          ? look.secondary.withValues(alpha: 0.35)
          : look.primary,
    );
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: look.background,
        border: Border(top: BorderSide(color: look.divider, width: 0.5)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          tool(Icons.arrow_back, 'Страница назад', !isStart && pane.canBack ? pane.back : null),
          tool(Icons.arrow_forward, 'Страница вперёд', !isStart && pane.canForward ? pane.forward : null),
          if (!isStart && onTv != null)
            Press(
              label: 'Видео на телевизор',
              squeezes: false,
              touch: Touch.act,
              onTap: onTv,
              child: SizedBox.square(
                dimension: 44,
                child: Center(child: AxrMark(color: look.primary, isOn: true, height: 25)),
              ),
            ),
          tool(Icons.home_outlined, 'Закладки', isStart ? null : onHome),
          tool(
            isMarked ? Icons.star : Icons.star_border,
            isMarked ? 'Убрать закладку' : 'В закладки',
            isStart ? null : onMark,
            isOn: isMarked && !isStart,
          ),
        ],
      ),
    );
  }
}
