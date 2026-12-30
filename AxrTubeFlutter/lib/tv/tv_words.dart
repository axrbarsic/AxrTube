import 'dart:async';

import '../transcript/web_vtt.dart';

/// Стенограмма, которую телефон прислал телевизору. Молчит телефон недолго — ждём, иначе телевизор спросит сам.
class TvWords {
  TvWords({this.patience = const Duration(seconds: 8)});

  final Duration patience;
  String? _id;
  Completer<List<Cue>> _cues = Completer();

  void take(String id, List<Cue> cues) {
    if (_id != id || _cues.isCompleted) _cues = Completer();
    _id = id;
    _cues.complete(cues);
    onNews?.call(id);
  }

  /// Пришёл текст: возможно, взамен прежнего, уже по-русски.
  void Function(String id)? onNews;

  Future<List<Cue>?> of(String id) async {
    if (_id != id) {
      _id = id;
      _cues = Completer();
    }
    return _cues.future.then<List<Cue>?>((cues) => cues).timeout(patience, onTimeout: () => null);
  }
}
