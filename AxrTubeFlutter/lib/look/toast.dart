import 'dart:async';

import 'package:flutter/material.dart';

/// Короткие сообщения внизу экрана. Новое сразу заменяет прежнее.
class Toasts extends ValueNotifier<String?> {
  Toasts() : super(null);

  Timer? _timer;

  void show(String text, {Duration time = const Duration(seconds: 4)}) {
    _timer?.cancel();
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
        child: IgnorePointer(
          child: ValueListenableBuilder(
            valueListenable: toasts,
            builder: (_, text, _) => AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: text == null ? const SizedBox.shrink() : _Bubble(text, key: ValueKey(text)),
            ),
          ),
        ),
      ),
    ],
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Center(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
        decoration: BoxDecoration(color: const Color(0xBF000000), borderRadius: BorderRadius.circular(20)),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium!.copyWith(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: Colors.white,
            decoration: TextDecoration.none,
          ),
        ),
      ),
    ),
  );
}
