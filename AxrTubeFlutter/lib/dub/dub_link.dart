import 'package:flutter/services.dart';

import 'dub_words.dart';
import 'phrases.dart';

/// Что рассказывает голос: насколько он впереди ролика, во сколько раз быстрее речи и звучит ли прямо сейчас.
/// [plan] — когда прозвучат готовые фразы; пусто, если с прошлого раза ничего не сдвинулось.
typedef DubNews = ({String id, Duration supply, double ratio, bool talks, Map<int, DubSlot> plan, String? error});

/// Голос на самом телефоне: готовит фразы и говорит их вместе с роликом.
abstract interface class DubLink {
  /// `false`, если плеер ещё не готов. Пустой текст — перевод придёт позже, через [add].
  Future<bool> start(String id, String folder, int speaker, List<Phrase> phrases);
  Future<void> stop();

  /// Готов перевод ещё нескольких фраз: место фразы и её текст.
  Future<void> add(String id, Map<int, String> texts);

  /// Дальше в ролике услышаны ещё фразы.
  Future<void> more(String id, List<Phrase> phrases);

  /// Перевод на русский на самом телефоне; `null` — не вышло.
  Future<List<String>?> translate(String folder, String language, List<String> texts);

  /// Переводчик больше не нужен.
  Future<void> rest();

  /// Сумма файла, под которой его хранит git; `null` — прочитать не удалось.
  Future<String?> blob(String path);

  /// SHA-256 файла; `null` — прочитать не удалось.
  Future<String?> hash(String path);
  set onNews(void Function(DubNews news) listener);
}

class SystemDub implements DubLink {
  static const _channel = MethodChannel('axrtube/dub');

  /// Тройками: номер фразы, начало и конец в миллисекундах.
  static Map<int, DubSlot> slots(Object? list) {
    final all = [if (list is List) ...list.whereType<num>()];
    return {
      for (var at = 0; at + 2 < all.length; at += 3)
        all[at].toInt(): (
          start: Duration(milliseconds: all[at + 1].round()),
          end: Duration(milliseconds: all[at + 2].round()),
        ),
    };
  }

  @override
  Future<bool> start(String id, String folder, int speaker, List<Phrase> phrases) async =>
      await _channel.invokeMethod<bool>('start', {
        'id': id,
        'folder': folder,
        'speaker': speaker,
        ..._facts(phrases),
      }) ??
      false;

  static Map<String, Object> _facts(List<Phrase> phrases) => {
    'texts': [for (final phrase in phrases) phrase.text.isEmpty ? null : phrase.text],
    'times': [
      for (final phrase in phrases) ...[phrase.start.inMilliseconds, phrase.end.inMilliseconds],
    ],
  };

  @override
  Future<void> more(String id, List<Phrase> phrases) => _channel.invokeMethod('more', {'id': id, ..._facts(phrases)});

  @override
  Future<void> stop() => _channel.invokeMethod('stop');

  @override
  Future<void> add(String id, Map<int, String> texts) => _channel.invokeMethod('add', {
    'id': id,
    'places': [...texts.keys],
    'texts': [...texts.values],
  });

  @override
  Future<List<String>?> translate(String folder, String language, List<String> texts) =>
      _channel.invokeListMethod('translate', {'folder': folder, 'language': language, 'texts': texts});

  @override
  Future<void> rest() => _channel.invokeMethod('rest');

  @override
  Future<String?> blob(String path) => _channel.invokeMethod('blob', path);

  @override
  Future<String?> hash(String path) => _channel.invokeMethod('hash', path);

  @override
  set onNews(void Function(DubNews news) listener) => _channel.setMethodCallHandler((call) async {
    if (call.arguments case {'id': final String id} && final Map<Object?, Object?> facts) {
      listener((
        id: id,
        supply: Duration(milliseconds: (facts['supply'] as num? ?? 0).round()),
        ratio: (facts['ratio'] as num? ?? 0).toDouble(),
        talks: facts['talks'] as bool? ?? false,
        plan: slots(facts['plan']),
        error: facts['error'] as String?,
      ));
    }
  });
}
