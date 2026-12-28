import '../youtube/source_resolver.dart';

/// Что происходит с телевизором или колонкой.
enum ReceiverStage {
  /// Открыт список приёмников.
  preparing,
  connecting,
  playing,
  sound,
  failed,

  /// Объявлен в сети, но на подключение не отвечает.
  silent,
}

/// Приёмник AirPlay.
class Receiver {
  const Receiver(this.stage, this.name, {this.isApp = false, this.says});

  static Receiver? read(Object? data) {
    if (data case {'stage': final String stage, 'name': final String name}) {
      final known = ReceiverStage.values.where((one) => one.name == stage).firstOrNull;
      return known == null ? null : Receiver(known, name);
    }
    return null;
  }

  final ReceiverStage stage;

  /// Не AirPlay, а AxrTube на самом телевизоре: ролик он открывает и ведёт сам.
  final bool isApp;
  final String name;

  /// Телевизор сам рассказал, чем занят.
  final String? says;

  String get _who => name.isEmpty ? 'телевизоре' : '«$name»';

  /// Строка поверх видео; `null` — говорить не о чем.
  String? get text => isApp ? _ownText : _airPlayText;

  String? get _ownText => switch (stage) {
    ReceiverStage.connecting => 'AXR Link: подключаюсь к телевизору…',
    ReceiverStage.playing => says ?? 'AXR Link: играет на телевизоре',
    ReceiverStage.failed => 'AXR Link: телевизор не отвечает',
    _ => null,
  };

  String? get _airPlayText => switch (stage) {
    ReceiverStage.preparing || ReceiverStage.silent => null,
    ReceiverStage.connecting => name.isEmpty ? 'Подключаюсь к телевизору…' : 'Подключаюсь: «$name»…',
    ReceiverStage.playing => 'Играет на $_who',
    ReceiverStage.sound => 'На $_who идёт только звук',
    ReceiverStage.failed => name.isEmpty ? 'Телевизор не показывает' : '«$name» не показывает',
  };

  /// Телевизор выбран, а не просто открыт список.
  bool get isChosen => stage != ReceiverStage.preparing && stage != ReceiverStage.silent;

  bool get canRetry => stage == ReceiverStage.failed;
}

/// Скачанный файл телевизору не отдать: для него ролик открывается заново, из сети.
class ReceiverSource {
  String? _asked;

  bool isNeeded(Receiver? receiver, PlayableSource? source, {required bool withPicture}) {
    if (receiver == null || receiver.isApp || receiver.stage == ReceiverStage.silent) {
      _asked = null;
      return false;
    }
    final id = source?.info.videoId;
    if (!withPicture || source == null || source.isHls || source.canKeep || _asked == id) return false;
    _asked = id;
    return true;
  }
}

/// Телевизор выбрали, а он не отозвался: говорит об этом один раз.
class ReceiverHints {
  ReceiverHints(this._show);

  final void Function(String text) _show;
  String? _last;

  void see(Receiver? receiver) {
    final name = receiver?.stage == ReceiverStage.silent ? receiver!.name : null;
    if (name == _last) return;
    _last = name;
    if (name == null) return;
    _show(
      '«$name» виден в сети, но не отвечает. Проверьте, что телефон с ним в одном Wi-Fi, и перезапустите телевизор',
    );
  }
}
