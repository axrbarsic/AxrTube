import 'package:flutter/services.dart';

import 'phrases.dart';

/// Что рассказывает голос: насколько он впереди ролика и во сколько раз быстрее речи.
typedef DubNews = ({String id, Duration supply, double ratio, String? error});

/// Голос на самом телефоне: готовит фразы и говорит их вместе с роликом.
abstract interface class DubLink {
  /// `false`, если плеер ещё не готов.
  Future<bool> start(String id, String folder, int speaker, List<Phrase> phrases);
  Future<void> stop();

  /// SHA-256 файла; `null` — прочитать не удалось.
  Future<String?> hash(String path);
  set onNews(void Function(DubNews news) listener);
}

class SystemDub implements DubLink {
  static const _channel = MethodChannel('axrtube/dub');

  @override
  Future<bool> start(String id, String folder, int speaker, List<Phrase> phrases) async =>
      await _channel.invokeMethod<bool>('start', {
        'id': id,
        'folder': folder,
        'speaker': speaker,
        'texts': [for (final phrase in phrases) phrase.text],
        'times': [
          for (final phrase in phrases) ...[phrase.start.inMilliseconds, phrase.end.inMilliseconds],
        ],
      }) ??
      false;

  @override
  Future<void> stop() => _channel.invokeMethod('stop');

  @override
  Future<String?> hash(String path) => _channel.invokeMethod('hash', path);

  @override
  set onNews(void Function(DubNews news) listener) => _channel.setMethodCallHandler((call) async {
    if (call.arguments case {'id': final String id} && final Map<Object?, Object?> facts) {
      listener((
        id: id,
        supply: Duration(milliseconds: (facts['supply'] as num? ?? 0).round()),
        ratio: (facts['ratio'] as num? ?? 0).toDouble(),
        error: facts['error'] as String?,
      ));
    }
  });
}
