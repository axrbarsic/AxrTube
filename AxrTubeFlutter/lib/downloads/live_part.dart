import 'package:flutter/widgets.dart';

import '../core/calm.dart';
import 'sound_library.dart';

/// Проценты закачки. О них узнают только те, кто их показывает: список и карточки целиком из-за них не строятся.
class DownloadTicks extends ChangeNotifier {
  DownloadTicks(this._calm);

  final Calm _calm;
  bool _isGone = false;

  /// Чаще глаз не заметит, а экран устанет.
  static Duration step = const Duration(milliseconds: 500);

  final _clock = Stopwatch();

  /// Пока листают, проценты стоят.
  void tick() => _calm.later(this, _tell);

  void _tell() {
    if (_isGone || _clock.isRunning && _clock.elapsed < step) return;
    _clock
      ..reset()
      ..start();
    notifyListeners();
  }

  @override
  void dispose() {
    _isGone = true;
    super.dispose();
  }
}

/// Перестраивает только своё содержимое, пока ролик качается.
class LivePart extends StatelessWidget {
  const LivePart({required this.library, required this.videoId, required this.builder, super.key});

  final SoundLibrary library;
  final String videoId;

  /// Доля скачанного: `null`, если ролик не скачан и не в очереди.
  final Widget Function(BuildContext context, double? part) builder;

  @override
  Widget build(BuildContext context) => library.isActive(videoId)
      ? ListenableBuilder(
          listenable: library.ticks,
          builder: (context, _) => builder(context, library.progress(videoId)),
        )
      : builder(context, library.progress(videoId));
}
