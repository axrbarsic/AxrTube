import '../settings/settings.dart';

/// Картинка или один звук. Боевой режим и выбор человека важнее экономии трафика.
class PictureChoice {
  PictureChoice(this._settings);

  final Settings _settings;

  /// Ролики, для которых картинку или один звук выбрали вручную.
  String? _pictureFor, _soundFor;

  /// Сеть сейчас платная.
  bool isCostly = false;

  void choose(String videoId, {required bool withPicture}) {
    _pictureFor = withPicture ? videoId : null;
    _soundFor = withPicture ? null : videoId;
  }

  bool isSoundOnly(String? videoId) {
    if (_settings.combatMode) return true;
    if (videoId != null && _soundFor == videoId) return true;
    if (videoId != null && _pictureFor == videoId) return false;
    return switch (_settings.dataSaver) {
      DataSaver.off => false,
      DataSaver.cellular => isCostly,
      DataSaver.always => true,
    };
  }
}
