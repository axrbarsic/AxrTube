import 'dart:async';

import 'package:flutter/material.dart';

/// Короткие сообщения внизу экрана. Новое сразу заменяет прежнее.
class Toasts extends ValueNotifier<String?> {
  Toasts() : super(null);

  Timer? _timer;

  /// Кнопка в сообщении: слово и что сделать.
  (String, VoidCallback)? action;

  void show(String text, {Duration time = const Duration(seconds: 4), (String, VoidCallback)? action}) {
    _timer?.cancel();
    this.action = action;
    value = text;
    _timer = Timer(time, () => value = null);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

/// Кладёт сообщения поверх всего приложения.
class ToastLayer extends StatelessWidget {
  const ToastLayer({required this.toasts, required this.child, super.key});

  final Toasts toasts;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      child,
      Positioned(
        left: 20,
        right: 20,
        bottom: 100 + MediaQuery.viewPaddingOf(context).bottom,
        child: ValueListenableBuilder(
          valueListenable: toasts,
          builder: (_, text, _) => IgnorePointer(
            ignoring: text == null || toasts.action == null,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: text == null ? const SizedBox.shrink() : _Bubble(text, toasts.action, key: ValueKey(text)),
            ),
          ),
        ),
      ),
    ],
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.text, this.action, {super.key});

  final String text;
  final (String, VoidCallback)? action;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium!.copyWith(
      fontSize: 15,
      fontWeight: FontWeight.w600,
      color: Colors.white,
      decoration: TextDecoration.none,
    );
    return Semantics(
      liveRegion: true,
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
          decoration: BoxDecoration(color: const Color(0xBF000000), borderRadius: BorderRadius.circular(20)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  text,
                  textAlign: TextAlign.center,
                  maxLines: action == null ? null : 2,
                  overflow: action == null ? null : TextOverflow.ellipsis,
                  style: style,
                ),
              ),
              if (action case (final word, final job))
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: job,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 8, 2, 8),
                    child: Text(word, style: style.copyWith(color: const Color(0xFF6AB7FF))),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
