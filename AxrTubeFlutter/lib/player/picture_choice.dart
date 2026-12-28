import '../cinema/cinema_file.dart';
import '../settings/settings.dart';

/// Картинка или один звук. Боевой режим и выбор человека важнее экономии трафика.
class PictureChoice {
  PictureChoice(this._settings, {required this._isMetered, required this._isOnScreen});

  static Future<bool> never() async => false;
  static bool always() => true;

  final Settings _settings;
  final Future<bool> Function() _isMetered;
  final bool Function() _isOnScreen;

  /// Ролики, для которых картинку или один звук выбрали вручную.
  String? _pictureFor, _soundFor;

  /// Сеть платная. Короткий скачок Wi-Fi не считается: каждая пересборка потока слышна провалом звука.
  bool _isCostly = false;
  DateTime? _changedAt, _lookedAt;

  static const _settling = Duration(seconds: 15), _often = Duration(seconds: 3);

  /// Ролик открывается: берём сеть, какая есть.
  Future<void> settle() async {
    _changedAt = null;
    if (_settings.dataSaver == DataSaver.cellular) _isCostly = await _isMetered();
  }

  /// `true` — сеть действительно сменилась. К видео возвращаемся, только когда экран виден.
  Future<bool> hasChanged(DateTime now) async {
    if (_settings.dataSaver != DataSaver.cellular) return false;
    if (_lookedAt case final last? when now.difference(last) < _often) return false;
    _lookedAt = now;
    final isCostly = await _isMetered();
    if (isCostly == _isCostly) {
      _changedAt = null;
      return false;
    }
    final since = _changedAt ??= now;
    if (now.difference(since) < _settling || !isCostly && !_isOnScreen()) return false;
    _isCostly = isCostly;
    _changedAt = null;
    return true;
  }

  void choose(String videoId, {required bool withPicture}) {
    _pictureFor = withPicture ? videoId : null;
    _soundFor = withPicture ? null : videoId;
  }

  bool isSoundOnly(String? videoId) {
    if (_settings.combatMode) return true;
    if (videoId != null && _soundFor == videoId) return true;
    if (videoId != null && _pictureFor == videoId) return false;
    // Фильм лежит на устройстве или его качает торрент: экономия трафика роликов к нему не относится.
    if (isCinema(videoId)) return false;
    return _settings.isSoundOnly(isMetered: _isCostly);
  }
}
