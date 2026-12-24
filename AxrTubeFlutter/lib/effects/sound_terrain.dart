import 'dart:ui';

/// Рельеф из звука: каждая строка картинки — громкость полос в одно мгновение.
/// Новая строка встаёт спереди, старые уходят вдаль, как на волнах в версии для iPhone.
class SoundTerrain {
  static const bands = 24, rows = 96;

  /// Строк в секунду: на столько же рядов в секунду летит камера.
  static const speed = 24.0;

  final _smooth = List<double>.filled(bands, 0);
  List<double> _target = List.filled(bands, 0);
  Image? _image;
  double _flown = 0;

  Image get image => _image ??= _draw(null);

  /// Доля пути до следующей строки: рельеф сдвигается на неё плавно.
  double get fraction => _flown % 1;
  double get flown => _flown;

  double get energy => _smooth.fold(0.0, (sum, value) => sum + value) / bands;

  void hear(List<double> sound) => _target = sound;

  /// Звука нет: рельеф плавно оседает.
  void silence() => _target = List.filled(bands, 0);

  void advance(double seconds) {
    for (var band = 0; band < bands; band++) {
      final to = _target[band], rate = to > _smooth[band] ? 28.0 : 7.0;
      _smooth[band] += (to - _smooth[band]) * (1 - 1 / (1 + rate * seconds));
    }
    final before = _flown.floor();
    _flown += seconds * speed;
    if (_flown.floor() == before) return;
    final old = _image;
    _image = _draw(old);
    old?.dispose();
  }

  Image _draw(Image? old) {
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder);
    const width = bands * 1.0, height = rows * 1.0;
    canvas.drawRect(const Rect.fromLTWH(0, 0, width, height), Paint()..color = const Color(0xFF000000));
    if (old != null) canvas.drawImage(old, const Offset(0, 1), Paint()..blendMode = BlendMode.src);
    for (var band = 0; band < bands; band++) {
      final level = (_smooth[band] * 255).round().clamp(0, 255);
      canvas.drawRect(
        Rect.fromLTWH(band * 1.0, 0, 1, 1),
        Paint()
          ..isAntiAlias = false
          ..color = Color.fromARGB(255, level, level, level),
      );
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync(bands, rows);
    picture.dispose();
    return image;
  }

  void dispose() => _image?.dispose();
}
