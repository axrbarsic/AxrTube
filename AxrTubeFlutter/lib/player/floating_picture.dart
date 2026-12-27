import 'dart:async';

import 'package:flutter/material.dart';
import 'playback.dart';

import '../app/services.dart';
import '../look/native_view.dart';

/// «Картинка в картинке»: система уменьшает всё окно, поэтому в нём остаётся одно видео.
class FloatingPicture extends StatefulWidget {
  const FloatingPicture({required this.child, super.key});

  final Widget child;

  @override
  State<FloatingPicture> createState() => _FloatingPictureState();
}

class _FloatingPictureState extends State<FloatingPicture> {
  late final _services = Scope.of(context);
  StreamSubscription<bool>? _changes;
  bool _isFloating = false;

  /// О чём система уже знает.
  double? _told;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_changes != null) return;
    _changes = _services.device.floating.listen((isFloating) => setState(() => _isFloating = isFloating));
    _services.playback.state.addListener(_tell);
    _services.playback.addListener(_tell);
  }

  /// Окошко нужно, только пока видео играет: иначе приложение просто сворачивается. На телевизоре его нет вовсе.
  void _tell() {
    final playback = _services.playback, state = playback.state.value;
    final aspect = !_services.isTv && playback.withPicture && state.isPlaying && playback.settings.allowsFloating
        ? state.picture?.aspect
        : null;
    if (aspect == _told) return;
    _told = aspect;
    unawaited(_services.device.allowFloating(aspect));
  }

  @override
  void dispose() {
    unawaited(_changes?.cancel());
    _services.playback.state.removeListener(_tell);
    _services.playback.removeListener(_tell);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      // Экраны остаются живыми, но не рисуются и не анимируются.
      TickerMode(
        enabled: !_isFloating,
        child: Offstage(offstage: _isFloating, child: widget.child),
      ),
      if (_isFloating)
        ColoredBox(
          color: Colors.black,
          child: ValueListenableBuilder(
            valueListenable: _services.playback.state,
            builder: (_, state, _) => state.picture == null
                ? const SizedBox.expand()
                : Center(
                    child: AspectRatio(
                      aspectRatio: state.picture!.aspect,
                      child: NativeView.video(state.picture!.texture),
                    ),
                  ),
          ),
        ),
    ],
  );
}
