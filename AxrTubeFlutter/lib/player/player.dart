import 'dart:async';

import 'package:flutter/services.dart';

import '../cinema/cinema_file.dart';
import '../youtube/source_resolver.dart';
import 'playback_stats.dart';
import 'receiver.dart';

/// Высота кадра и привычная подпись к ней.
typedef PictureSize = ({int height, int label});

/// Отрезок ролика.
typedef Stretch = ({Duration from, Duration to});

/// Звуковая дорожка: оригинал или перевод.
typedef SoundTrack = ({String language, String name, bool isOriginal, bool isSelected});

/// Что сейчас делает плеер.
class PlayerState {
  const PlayerState({
    this.isPlaying = false,
    this.isLoading = false,
    this.isEnded = false,
    this.wants,
    this.videoId,
    this.buffered = Duration.zero,
    this.kept = const [],
    this.isWhole = false,
    this.picture,
    this.isShown,
    this.position = Duration.zero,
    this.duration,
    this.traffic = 0,
    this.stats,
    this.pictures = const [],
    this.sounds = const [],
    this.words = const [],
    this.error,
    this.receiver,
  });

  factory PlayerState.read(Map<Object?, Object?> data) => PlayerState(
    isPlaying: data['playing'] == true,
    isLoading: data['loading'] == true,
    isEnded: data['ended'] == true,
    wants: data['wants'] as bool?,
    videoId: data['video'] as String?,
    buffered: Duration(milliseconds: data['buffered'] as int? ?? 0),
    kept: switch (data['kept']) {
      final List<double> ends => [
        for (var index = 0; index + 1 < ends.length; index += 2) (from: _time(ends[index]), to: _time(ends[index + 1])),
      ],
      _ => const [],
    },
    isWhole: data['whole'] == true,
    picture: switch ((data['texture'], data['width'], data['height'])) {
      (final int texture, final int width, final int height) when width > 0 && height > 0 => (
        texture: texture,
        aspect: width / height,
      ),
      _ => null,
    },
    isShown: data['shown'] as bool?,
    position: Duration(milliseconds: data['position'] as int? ?? 0),
    duration: switch (data['duration']) {
      final int value => Duration(milliseconds: value),
      _ => null,
    },
    traffic: data['traffic'] as int? ?? 0,
    stats: switch (data['stats']) {
      {
        'width': final int width,
        'height': final int height,
        'codec': final String? codec,
        'bitrate': final int bitrate,
        'network': final int network,
        'dropped': final int dropped,
        'stalls': final int stalls,
      } =>
        (
          width: width,
          height: height,
          codec: codec,
          bitrate: bitrate,
          network: network,
          dropped: dropped,
          stalls: stalls,
        ),
      _ => null,
    },
    pictures: [
      for (final map in data['pictures'] as List<Object?>? ?? const [])
        if (map case {'height': final int height, 'label': final int label}) (height: height, label: label),
    ],
    sounds: readSounds(data['sounds']),
    words: readSounds(data['words']),
    error: data['error'] as String?,
    receiver: Receiver.read(data['tv']),
  );

  static List<SoundTrack> readSounds(Object? list) => [
    for (final map in list as List<Object?>? ?? const [])
      if (map case {'language': final String language, 'name': final String name})
        (language: language, name: name, isOriginal: map['original'] == true, isSelected: map['selected'] == true),
  ];

  static Duration _time(double seconds) => Duration(milliseconds: (seconds * 1000).round());

  final bool isPlaying, isLoading, isEnded;

  /// Плеер играет или заиграет, как только сможет; `null` — плеер об этом не говорит.
  final bool? wants;

  /// Какой ролик открыт в службе: она живёт дольше экрана.
  final String? videoId;
  final Duration position, buffered;

  /// Что лежит в кэше просмотра, и весь ли там ролик.
  final List<Stretch> kept;
  final bool isWhole;

  /// Картинка, если она есть у источника.
  final ({int texture, double aspect})? picture;

  /// Дошёл ли кадр до экрана; `null`, если места под картинку сейчас нет.
  final bool? isShown;
  final Duration? duration;

  /// Сколько байт пришло из сети на этот ролик.
  final int traffic;
  final StreamStats? stats;

  /// Из чего можно выбрать качество и звук.
  final List<PictureSize> pictures;
  final List<SoundTrack> sounds;

  /// Субтитры внутри файла фильма.
  final List<SoundTrack> words;
  final String? error;

  /// Телевизор или колонка, если выбраны.
  final Receiver? receiver;
}

/// Плеер, каким его видят экраны. Сам он живёт в службе системы.
abstract interface class Player {
  Stream<PlayerState> get states;

  /// То, что слышно сейчас: 56 столбиков громкости и за ними 128 точек волны.
  Stream<List<double>> get scope;

  /// Нажаты «следующий» (`true`) или «прошлый» на блокировке либо наушниках.
  Stream<bool> get turns;

  /// [hasCover] — показывать ли обложку на экране блокировки: она стоит трафика.
  Future<void> open(PlayableSource source, {Duration start = Duration.zero, bool hasCover = true});
  Future<void> toggle();
  Future<void> stop();
  Future<void> seek(Duration position);
  Future<void> setSpeed(double speed);

  /// Предел высоты кадра и язык звука; `null` — на усмотрение плеера.
  Future<void> setQuality(int? height);
  Future<void> setSound(String? language);

  /// Субтитры внутри файла; `null` — убрать.
  Future<void> setWords(String? track);

  /// Предложить ролик телевизору ещё раз.
  Future<void> retryReceiver();

  /// Системный список телевизоров; `false` — система его не открыла.
  Future<bool> chooseReceiver();
}

class SystemPlayer implements Player {
  static const _commands = MethodChannel('axrtube/player');
  static const _states = EventChannel('axrtube/player/state');
  static const _scope = EventChannel('axrtube/scope');

  @override
  late final Stream<PlayerState> states = _states.receiveBroadcastStream().map(
    (event) => PlayerState.read(event as Map<Object?, Object?>),
  );

  @override
  late final Stream<List<double>> scope = _scope.receiveBroadcastStream().map((event) => event as List<double>);

  @override
  late final Stream<bool> turns = _listenForTurns();

  Stream<bool> _listenForTurns() {
    final turns = StreamController<bool>.broadcast();
    _commands.setMethodCallHandler((call) async {
      if (call.method == 'turn') turns.add(call.arguments == 'next');
    });
    return turns.stream;
  }

  @override
  Future<void> open(PlayableSource source, {Duration start = Duration.zero, bool hasCover = true}) =>
      _commands.invokeMethod('open', {
        'id': source.info.videoId,
        'start': start.inMilliseconds,
        'duration': source.info.duration.inMilliseconds,
        'url': '${source.url}',
        'sound': source.sound?.toString(),
        'agent': source.agent,
        'keep': source.canKeep,
        'offline': source.isKept,
        'mime': source.isHls ? 'application/x-mpegURL' : source.mime,
        'headers': source.headers,
        'live': source.info.isLive,
        'blind': source.isBlind,
        'same': source.isSame,
        'title': source.info.title,
        'artist': source.info.channel,
        'artwork': hasCover && !isCinema(source.info.videoId)
            ? 'https://i.ytimg.com/vi/${source.info.videoId}/hqdefault.jpg'
            : null,
      });

  @override
  Future<void> toggle() => _commands.invokeMethod('toggle');

  @override
  Future<void> stop() => _commands.invokeMethod('stop');

  @override
  Future<void> setSpeed(double speed) => _commands.invokeMethod('speed', speed);

  @override
  Future<void> setQuality(int? height) => _commands.invokeMethod('quality', height);

  @override
  Future<void> setSound(String? language) => _commands.invokeMethod('sound', language);

  @override
  Future<void> setWords(String? track) => _commands.invokeMethod('words', track);

  @override
  Future<void> retryReceiver() => _commands.invokeMethod('receiver');

  @override
  Future<bool> chooseReceiver() async => await _commands.invokeMethod<bool>('receivers') ?? false;

  @override
  Future<void> seek(Duration position) => _commands.invokeMethod('seek', position.inMilliseconds);
}
