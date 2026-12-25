import '../journal/journal.dart';
import '../youtube/errors.dart';
import '../youtube/innertube.dart';
import '../youtube/player_info.dart';
import 'transcript_panel.dart';
import 'web_vtt.dart';

const _log = AppLog('Captions');

/// Пауза после просьбы YouTube не частить. Отказ действует на всю сеть, а повторы его продлевают,
/// поэтому каждая следующая пауза вдвое длиннее.
class CaptionGate {
  CaptionGate(this._name, this._now);

  static const _first = Duration(minutes: 15), _longest = Duration(hours: 2);

  final String _name;
  final DateTime Function() _now;
  DateTime? _closed;
  Duration _pause = _first;

  Future<T> run<T>(Future<T> Function() ask) async {
    if (_closed case final until? when _now().isBefore(until)) throw TooMany(until);
    try {
      final answer = await ask();
      _pause = _first;
      return answer;
    } on HttpFailure catch (error) {
      if (error.status != 429) rethrow;
      final until = _closed = _now().add(_pause);
      _log.error('$_name: YouTube просит не частить, пауза ${_pause.inMinutes} мин');
      _pause = _pause * 2 > _longest ? _longest : _pause * 2;
      throw TooMany(until);
    }
  }
}

/// Откуда брать текст ролика. Сначала панель стенограммы сайта; прямой адрес субтитров нужен,
/// только если в панели пусто, и спрашивается со своей паузой: лишние запросы к нему продлевают запрет.
class CaptionSource {
  CaptionSource(this._tube, {DateTime Function() now = DateTime.now})
    : _panel = CaptionGate('панель', now),
      _direct = CaptionGate('прямой адрес', now),
      _translation = CaptionGate('перевод', now);

  final InnerTube _tube;
  final CaptionGate _panel, _direct, _translation;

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
