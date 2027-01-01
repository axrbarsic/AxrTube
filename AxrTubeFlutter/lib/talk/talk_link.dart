import 'package:flutter/services.dart';

/// Что слушать: [languages] — язык и модель, которая его понимает; [people] — чем различать людей, или пусто.
typedef TalkOrder = ({
  String folder,
  Map<String, String> languages,
  String people,
  Duration patience,
  bool isQuiet,
  bool withoutNoise,
});

/// Что пришло с телефона, пока он слушает.
sealed class TalkNews {
  const TalkNews();
}

/// Микрофон включён; [knowsPeople] — людей различаем.
class TalkListening extends TalkNews {
  const TalkListening({required this.knowsPeople});
  final bool knowsPeople;
}

/// Больше не слушает; [trouble] — почему, если сам не смог.
class TalkOver extends TalkNews {
  const TalkOver([this.trouble]);
  final String? trouble;
}

/// Человек не разрешил микрофон.
class TalkDenied extends TalkNews {
  const TalkDenied();
}

/// Громкость от нуля до единицы и сколько кусков звука потеряно.
class TalkLevel extends TalkNews {
  const TalkLevel(this.level, this.lost);
  final double level;
  final int lost;
}

/// Строки о словах и людях.
class TalkLines extends TalkNews {
  const TalkLines(this.lines);
  final String lines;
}

/// Микрофон и голос телефона.
abstract interface class TalkLink {
  Future<void> start(TalkOrder order);

  /// Пока телефон говорит сам, он себя не слушает.
  Future<void> mute({required bool isMuted});
  Future<void> stop();

  /// Сохраняет сказанное файлом WAV, время от начала разговора. `false` — этого звука уже нет.
  Future<bool> keep(int from, int to, String path);

  /// Читает вслух; `true` — договорил до конца.
  Future<bool> say(String text, {required String language, required String folder, required int speaker});
  Future<bool> play(String path);
  Future<void> hush();

  /// Освобождает память голоса.
  Future<void> rest();
  set onNews(void Function(TalkNews news) listener);
}

class SystemTalk implements TalkLink {
  static const _channel = MethodChannel('axrtube/talk');

  @override
  Future<void> start(TalkOrder order) => _channel.invokeMethod('start', {
    'folder': order.folder,
    'languages': [for (final MapEntry(:key, :value) in order.languages.entries) '$key=$value'].join(' '),
    'people': order.people,
    'patience': order.patience.inMilliseconds,
    'quiet': order.isQuiet,
    'clean': order.withoutNoise,
  });

  @override
  Future<void> mute({required bool isMuted}) => _channel.invokeMethod('mute', isMuted);
  @override
  Future<void> stop() => _channel.invokeMethod('stop');
  @override
  Future<bool> keep(int from, int to, String path) async =>
      await _channel.invokeMethod<bool>('keep', {'from': from, 'to': to, 'path': path}) ?? false;

  @override
  Future<bool> say(String text, {required String language, required String folder, required int speaker}) async =>
      await _channel.invokeMethod<bool>('say', {
        'text': text,
        'language': language,
        'folder': folder,
        'speaker': speaker,
      }) ??
      false;

  @override
  Future<bool> play(String path) async => await _channel.invokeMethod<bool>('play', path) ?? false;
  @override
  Future<void> hush() => _channel.invokeMethod('hush');
  @override
  Future<void> rest() => _channel.invokeMethod('rest');

  @override
  set onNews(void Function(TalkNews news) listener) => _channel.setMethodCallHandler((call) async {
    final news = read(call.arguments);
    if (news != null) listener(news);
  });

  static TalkNews? read(Object? news) => switch (news) {
    {'state': 'listening', 'people': final bool people} => TalkListening(knowsPeople: people),
    {'state': 'over'} => const TalkOver(),
    {'state': 'failed', 'why': final Object? why} => TalkOver('$why'),
    {'state': 'denied'} => const TalkDenied(),
    {'level': final double level, 'lost': final int lost} => TalkLevel(level, lost),
    {'lines': final String lines} => TalkLines(lines),
    _ => null,
  };
}
