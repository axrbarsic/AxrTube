import 'package:flutter/services.dart';

import 'dub_words.dart';
import 'phrases.dart';
import 'voice_piece.dart';

/// Что рассказывает голос: насколько он впереди ролика, во сколько раз быстрее речи и звучит ли прямо сейчас.
/// [plan] — когда прозвучат готовые фразы; пусто, если с прошлого раза ничего не сдвинулось.
typedef DubNews = ({String id, Duration supply, double ratio, bool talks, Map<int, DubSlot> plan, String? error});

/// Голос на самом телефоне: готовит фразы и говорит их вместе с роликом.
abstract interface class DubLink {
  /// `false`, если плеер ещё не готов. Пустой текст — перевод придёт позже, через [add].
  /// [isAway] — ролик идёт на телевизоре: фразы не звучат здесь, а отдаются в [onPiece].
  Future<bool> start(String id, String folder, int speaker, List<Phrase> phrases, {bool isAway = false});

  /// Телефон озвучивает для телевизора: свёрнутым не засыпать.
  Future<void> hold({required bool isNeeded});

  /// Телевизор рассказал, где сейчас ролик.
  Future<void> place(String id, Duration position, {required bool isPlaying});
  Future<void> stop();

  /// Готов перевод ещё нескольких фраз: место фразы и её текст.
  Future<void> add(String id, Map<int, String> texts);

  /// Кому какой голос: место фразы и номер голоса. [isWhole] — остальные фразы скажет общий.
  /// Пока нет, фразы без голоса ждут. Умеет это только Android.
  Future<void> cast(String id, Map<int, int> voices, {required bool isWhole});

  /// Дальше в ролике услышаны ещё фразы.
  Future<void> more(String id, List<Phrase> phrases);

  /// Перевод на самом телефоне; `null` — не вышло.
  Future<List<String>?> translate(String folder, String language, String target, List<String> texts);

  /// Переводчик больше не нужен.
  Future<void> rest();

  /// Сумма файла, под которой его хранит git; `null` — прочитать не удалось.
  Future<String?> blob(String path);

  /// SHA-256 файла; `null` — прочитать не удалось.
  Future<String?> hash(String path);
  set onNews(void Function(DubNews news) listener);
  set onPiece(void Function(String id, VoicePiece piece) listener);
}

class SystemDub implements DubLink, VoiceMouth {
  SystemDub() {
    _channel.setMethodCallHandler((call) async {
      final facts = call.arguments;
      if (facts is Map<Object?, Object?>) call.method == 'piece' ? _piece(facts) : _news(facts);
    });
  }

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
  Future<bool> start(String id, String folder, int speaker, List<Phrase> phrases, {bool isAway = false}) async =>
      await _channel.invokeMethod<bool>('start', {
        'id': id,
        'folder': folder,
        'speaker': speaker,
        'away': isAway,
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
  Future<void> hold({required bool isNeeded}) => _channel.invokeMethod('hold', isNeeded);
  @override
  Future<void> place(String id, Duration position, {required bool isPlaying}) =>
      _channel.invokeMethod('place', {'id': id, 'at': position.inMilliseconds, 'playing': isPlaying});

  @override
  Future<bool> listen(String id) async => await _channel.invokeMethod<bool>('listen', id) ?? false;

  @override
  Future<bool> give(String id, VoicePiece piece) async =>
      await _channel.invokeMethod<bool>('give', {
        'id': id,
        'index': piece.index,
        'at': piece.start.inMilliseconds,
        'end': piece.end.inMilliseconds,
        'sound': piece.sound,
      }) ??
      false;

  @override
  Future<void> stop() => _channel.invokeMethod('stop');

  @override
  Future<void> add(String id, Map<int, String> texts) => _channel.invokeMethod('add', {
    'id': id,
    'places': [...texts.keys],
    'texts': [...texts.values],
  });

  @override
  Future<void> cast(String id, Map<int, int> voices, {required bool isWhole}) => _channel.invokeMethod('cast', {
    'id': id,
    'places': [...voices.keys],
    'voices': [...voices.values],
    'whole': isWhole,
  });

  @override
  Future<List<String>?> translate(String folder, String language, String target, List<String> texts) => _channel
      .invokeListMethod('translate', {'folder': folder, 'language': language, 'target': target, 'texts': texts});

  @override
  Future<void> rest() => _channel.invokeMethod('rest');

  @override
  Future<String?> blob(String path) => _channel.invokeMethod('blob', path);

  @override
  Future<String?> hash(String path) => _channel.invokeMethod('hash', path);

  @override
  void Function(DubNews news)? onNews;
  @override
  void Function(String id, VoicePiece piece)? onPiece;

  void _news(Map<Object?, Object?> facts) {
    if (facts['id'] case final String id) {
      onNews?.call((
        id: id,
        supply: Duration(milliseconds: (facts['supply'] as num? ?? 0).round()),
        ratio: (facts['ratio'] as num? ?? 0).toDouble(),
        talks: facts['talks'] as bool? ?? false,
        plan: slots(facts['plan']),
        error: facts['error'] as String?,
      ));
    }
  }

  void _piece(Map<Object?, Object?> facts) {
    if (facts case {
      'id': final String id,
      'index': final int index,
      'at': final int at,
      'end': final int end,
      'text': final String text,
      'sound': final Uint8List sound,
    }) {
      onPiece?.call(id, (
        index: index,
        start: Duration(milliseconds: at),
        end: Duration(milliseconds: end),
        text: text,
        sound: sound,
      ));
    }
  }
}
