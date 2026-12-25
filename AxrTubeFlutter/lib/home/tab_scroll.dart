import 'dart:async';

import 'package:flutter/material.dart';

import '../app/pages.dart';
import '../app/services.dart';

/// Повторное нажатие на открытую вкладку: лента уходит вверх, а в самом верху обновляется.
mixin TabScroll<T extends StatefulWidget> on State<T> {
  final scroll = ScrollController();
  bool isTabRefreshing = false;
  ValueNotifier<int>? _taps;

  AppTab get tab;
  Future<void> reload();

  bool get isAtTop => !scroll.hasClients || scroll.offset < 8;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _taps ??= Scope.of(context).pages.reselected[tab]!..addListener(_reselected);
  }

  void _reselected() {
    if (isAtTop) {
      unawaited(_refresh());
    } else {
      unawaited(scroll.animateTo(0, duration: const Duration(milliseconds: 350), curve: Curves.easeOut));
    }
  }

  /// Повторные нажатия во время обновления не начинают его заново.
  Future<void> _refresh() async {
    if (isTabRefreshing) return;
    setState(() => isTabRefreshing = true);
    await reload();
    if (mounted) setState(() => isTabRefreshing = false);
  }

  @override
  void dispose() {
    _taps?.removeListener(_reselected);
    scroll.dispose();
    super.dispose();
  }
}
