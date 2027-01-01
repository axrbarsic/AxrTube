import 'dart:async';

import 'package:flutter/services.dart';

import '../journal/journal.dart';

/// Замер одного эффекта: сколько кадров вышло, сколько даёт экран и какая сейчас чёткость.
typedef EffectPace = ({int rate, int granted, double scale});

extension EffectPaceText on EffectPace {
  String get text => '$rate к/с из $granted, чёткость ${scale.toStringAsFixed(2)}';
}

/// Один живой эффект. Рисует его видеочип в Android, Flutter показывает готовую картинку.
class Effect {
  Effect._(this.texture);

  static const _log = AppLog('Effect');
  static const _channel = MethodChannel('axrtube/effects');
  static final _live = <int, Effect>{};

  /// Номер картинки для `Texture`.
  final int texture;

  /// Видеочип отказался: пора показать запасной вид.
  VoidCallback? onFailed;
  void Function(EffectPace pace)? onMeasured;

  /// Коснулись слова: туда и перемотать.
  ValueChanged<Duration>? onJump;

  /// Комната через камеру: что с ней сейчас.
  ValueChanged<String>? onRoom;

  /// Рисует прямо на экран телефона, а не картинкой для Flutter.
  bool get isDirect => texture < 0;

  /// [isDirect] — просьба: старый Android ответит обычной картинкой.
  /// [isUnder] — телевизор: окно ляжет под прозрачный экран Flutter.
  static Future<Effect> create(
    String kind, {
    required double density,
    bool isDirect = false,
    bool isUnder = false,
  }) async {
    _channel.setMethodCallHandler(_receive);
    final id = await _channel.invokeMethod<int>('create', {
      'kind': kind,
      'density': density,
      'isDirect': isDirect,
      'isUnder': isUnder,
    });
    if (id == null) throw PlatformException(code: 'effect');
    return _live[id] = Effect._(id);
  }

  static Future<void> _receive(MethodCall call) async {
    final news = call.arguments as Map<Object?, Object?>, effect = _live[news['id']];
    if (call.method == 'failed') effect?.onFailed?.call();
    if (call.method == 'deaf') _log.error('эффект не слышит звук: ${news['sound']}');
    if (call.method == 'room') effect?.onRoom?.call(news['state']! as String);
    if (call.method == 'jump') {
      effect?.onJump?.call(Duration(microseconds: ((news['seconds']! as double) * 1e6).round()));
    }
    if (call.method == 'measured') {
      effect?.onMeasured?.call((
        rate: news['rate']! as int,
        granted: news['granted']! as int,
        scale: news['scale']! as double,
      ));
    }
  }

  void resize(Size size) => _send('resize', {'width': size.width, 'height': size.height});

  void show({required bool isPlaying, required bool isVisible, required bool isCalm, required String theme}) =>
      _send('show', {'isPlaying': isPlaying, 'isVisible': isVisible, 'isCalm': isCalm, 'theme': theme});

  void tell(Map<String, Object?> news) => _send('tell', {'news': news});

  void dispose() {
    _live.remove(texture);
    _send('dispose', const {});
  }

  void _send(String method, Map<String, Object?> values) =>
      unawaited(_channel.invokeMethod<void>(method, {'id': texture, ...values}));
}
