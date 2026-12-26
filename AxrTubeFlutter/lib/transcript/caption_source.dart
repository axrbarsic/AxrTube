import '../core/saved_map.dart';
import '../journal/journal.dart';
import '../youtube/errors.dart';
import '../youtube/innertube.dart';
import '../youtube/player_info.dart';
import 'transcript_panel.dart';
import 'web_vtt.dart';

const _log = AppLog('Captions');

/// Пауза после просьбы YouTube не частить. Отказ действует на всю сеть, а повторы его продлевают,
/// поэтому каждая следующая пауза вдвое длиннее. Перезапуск приложения её не отменяет.
class CaptionGate {
  CaptionGate(this._name, this._now, [this._memory]) {
    if (_memory?[_key] case {'until': final int until, 'pause': final int pause}) {
      _closed = DateTime.fromMillisecondsSinceEpoch(until);
      _pause = Duration(minutes: pause);
    }
  }

  static const _first = Duration(minutes: 5), _longest = Duration(hours: 1);

  /// Чаще этого и нажатие «Повторить» не спрашивает YouTube.
  static const _tapInterval = Duration(seconds: 30);

  final String _name;
  final DateTime Function() _now;
  final SavedMap? _memory;
  DateTime? _closed, _asked;
  Duration _pause = _first;

  String get _key => 'captions $_name';

  /// Человек сам просит повторить: одна попытка разрешена раньше срока.
  void allowOnce() {
    if (_asked case final asked? when _now().difference(asked) < _tapInterval) return;
    _closed = null;
  }

  Future<T> run<T>(Future<T> Function() ask) async {
    if (_closed case final until? when _now().isBefore(until)) throw TooMany(until);
    final began = _asked = _now();
    try {
      final answer = await ask();
      // Успех, начатый до чужого отказа, дверь не открывает.
      final isClosedSince = _closed?.isAfter(began) ?? false;
      if (!isClosedSince && (_closed != null || _pause != _first)) {
        _closed = null;
        _pause = _first;
        _memory?[_key] = null;
      }
      return answer;
    } on HttpFailure catch (error) {
      if (error.status != 429) rethrow;
      // Два запроса шли вместе: пауза считается один раз.
      if (_closed case final until? when _now().isBefore(until)) throw TooMany(until);
      final until = _closed = _now().add(_pause);
      _log.error('$_name: YouTube просит не частить, пауза ${_pause.inMinutes} мин');
      _pause = _pause * 2 > _longest ? _longest : _pause * 2;
      _memory?[_key] = {'until': until.millisecondsSinceEpoch, 'pause': _pause.inMinutes};
      throw TooMany(until);
    }
  }
}

/// Откуда брать текст ролика. Сначала панель стенограммы сайта; прямой адрес субтитров нужен,
/// только если в панели пусто, и спрашивается со своей паузой: лишние запросы к нему продлевают запрет.
class CaptionSource {
  CaptionSource(this._tube, {DateTime Function() now = DateTime.now, SavedMap? memory})
    : _panel = CaptionGate('панель', now, memory),
      _direct = CaptionGate('прямой адрес', now, memory),
      _translation = CaptionGate('перевод', now, memory);

  final InnerTube _tube;
  final CaptionGate _panel, _direct, _translation;

  void allowOnce() {
    _panel.allowOnce();
    _direct.allowOnce();
  }

  /// Текст в виде WebVTT: так он и ложится на телефон.
  Future<String> text(Uri link) async {
    if (subject(link) case (final videoId, final language)?) {
      try {
        final cues = await _panel.run(() => TranscriptPanel.load(_tube, videoId, language));
        if (cues.isNotEmpty) return WebVtt.text(cues);
        _log.notice('$videoId: в панели пусто, пробую прямой адрес');
      } on TooMany {
        // Просят подождать: второй адрес сейчас только усугубит.
        rethrow;
      } on TubeError catch (error) {
        _log.error('$videoId: панель не ответила как обычно: $error');
      }
    }
    return _direct.run(() async => await _tube.page(link, minds: true) ?? '');
  }

  /// Перевод самого YouTube. Пустая строка, если он отказал: останется язык ролика.
  Future<String> russian(CaptionTrack track) async {
    try {
      return await _translation.run(() async => await _tube.page(track.inRussian, minds: true) ?? '');
    } on Exception {
      return '';
    }
  }

  /// Номер ролика и язык из адреса субтитров.
  static (String, String)? subject(Uri link) {
    final id = link.queryParameters['v'] ?? '', language = link.queryParameters['lang'] ?? '';
    return link.path.endsWith('/timedtext') && id.isNotEmpty && language.isNotEmpty ? (id, language) : null;
  }
}
