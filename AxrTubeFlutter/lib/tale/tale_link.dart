import 'package:flutter/services.dart';

import '../core/device.dart';

/// Прочитанная фраза: где она в звуке, сколько длится и где в ней тишина, миллисекунды; [end] — сколько байт в файле.
typedef TaleSaid = ({int at, int length, List<(int, int)> gaps, int end});

/// Слова видео и когда каждое звучит.
typedef TaleScript = ({
  List<String> texts,
  List<int> times,

  /// Номера слов, которые стоят вплотную к прошлому.
  List<int> joined,

  /// Номера слов, с которых начинается абзац.
  List<int> starts,
});

/// Голос и сборка видео на самом телефоне.
abstract interface class TaleLink {
  /// Язык текста; `null` — система не узнала.
  Future<String?> language(String text);

  /// Готовит голос и файл звука, от старого оставляет [from] байт. Возвращает частоту; `null` — голос не открылся.
  Future<int?> open(String folder, int speaker, String sound, {required int from});

  /// Дописывает фразу в файл, после неё тишина [pause] миллисекунд.
  Future<TaleSaid?> say(
    String text, {
    required String language,
    required double speed,
    required int pause,
    required int speaker,
  });
  Future<void> close();

  /// Картинка без звука с [from] по [to], миллисекунды. `false` — остановили.
  Future<bool> film(
    TaleScript script, {
    required String sound,
    required int rate,
    required int from,
    required int to,
    required String out,
  });

  /// Склеивает куски по [piece] миллисекунд и добавляет звук. `false` — остановили.
  Future<bool> join(
    List<String> parts, {
    required int piece,
    required String sound,
    required int rate,
    required String out,
  });
  Future<void> stop();
  Future<void> watch(String path);

  /// Сохраняет видео в «Фото» или галерею.
  Future<void> keep(String path);
  Future<void> share(String path);
  set onPart(void Function(double part) listener);
}

class SystemTale implements TaleLink {
  SystemTale(this._device);

  static const _channel = MethodChannel('axrtube/tale');

  /// Замер: шесть шагов не шумнее десяти, а работа в 1,6 раза быстрее.
  static const _steps = 6;

  final Device _device;

  @override
  Future<String?> language(String text) => _channel.invokeMethod('language', text);

  @override
  Future<int?> open(String folder, int speaker, String sound, {required int from}) =>
      _channel.invokeMethod('open', {'folder': folder, 'speaker': speaker, 'sound': sound, 'from': from});

  @override
  Future<TaleSaid?> say(
    String text, {
    required String language,
    required double speed,
    required int pause,
    required int speaker,
  }) async {
    final said = await _channel.invokeMapMethod<String, Object?>('say', {
      'text': text,
      'language': language,
      'speed': speed,
      'pause': pause,
      'steps': _steps,
      'speaker': speaker,
    });
    if (said == null) return null;
    final gaps = (said['gaps']! as List).cast<int>();
    return (
      at: said['at']! as int,
      length: said['length']! as int,
      end: said['end']! as int,
      gaps: [for (var place = 0; place + 1 < gaps.length; place += 2) (gaps[place], gaps[place + 1])],
    );
  }

  @override
  Future<void> close() => _channel.invokeMethod('close');

  @override
  Future<bool> film(
    TaleScript script, {
    required String sound,
    required int rate,
    required int from,
    required int to,
    required String out,
  }) async =>
      await _channel.invokeMethod<bool>('film', {
        // Обычные списки: сжатые числа стороны читают по-разному.
        'texts': script.texts,
        'times': script.times,
        'joined': script.joined,
        'starts': script.starts,
        'sound': sound,
        'rate': rate,
        'from': from,
        'to': to,
        'out': out,
      }) ??
      false;

  @override
  Future<bool> join(
    List<String> parts, {
    required int piece,
    required String sound,
    required int rate,
    required String out,
  }) async =>
      await _channel.invokeMethod<bool>('join', {
        'parts': parts,
        'piece': piece,
        'sound': sound,
        'rate': rate,
        'out': out,
      }) ??
      false;

  @override
  Future<void> stop() => _channel.invokeMethod('stop');

  @override
  Future<void> watch(String path) => _channel.invokeMethod('watch', path);

  @override
  Future<void> keep(String path) => _channel.invokeMethod('keep', path);

  @override
  Future<void> share(String path) => _device.shareFiles([path]);

  @override
  set onPart(void Function(double part) listener) => _channel.setMethodCallHandler((call) async {
    if (call.arguments case final double part when call.method == 'part') listener(part);
  });
}
