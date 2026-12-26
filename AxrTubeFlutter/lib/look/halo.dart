import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Каким ореолом обведены надписи внутри: он отделяет буквы от пёстрой обложки.
class HaloStyle extends InheritedWidget {
  const HaloStyle({required this.shades, required super.child, super.key});

  final List<Shadow> shades;

  static List<Shadow> of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HaloStyle>()?.shades ?? const [];

  @override
  bool updateShouldNotify(HaloStyle old) => !identical(old.shades, shades);
}

/// Надпись с ореолом из [HaloStyle]. Обычную тень текста телефон размывает заново в каждом кадре, а на карточках
/// их десятки. Здесь ореол размывается один раз и дальше едет вместе со списком готовой картинкой.
class Halo extends SingleChildRenderObjectWidget {
  const Halo({required Text super.child, super.key});

  @override
  RenderHalo createRenderObject(BuildContext context) => RenderHalo(HaloStyle.of(context), _density(context));

  @override
  void updateRenderObject(BuildContext context, RenderHalo renderObject) => renderObject
    ..shades = HaloStyle.of(context)
    ..density = _density(context);

  static double _density(BuildContext context) => MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
}

class RenderHalo extends RenderProxyBox {
  RenderHalo(this._shades, this._density);

  List<Shadow> _shades;
  set shades(List<Shadow> shades) {
    if (listEquals(_shades, shades)) return;
    _shades = shades;
    _forget();
    markNeedsPaint();
  }

  /// Сколько точек экрана в одной логической.
  double _density;
  set density(double density) {
    if (_density == density) return;
    _density = density;
    _forget();
    markNeedsPaint();
  }

  ui.Image? _picture;
  (InlineSpan, TextScaler, BoxConstraints)? _drawn;

  /// Сколько раз ореол пришлось размывать.
  @visibleForTesting
  int drawings = 0;

  void _forget() {
    _picture?.dispose();
    _picture = null;
    _drawn = null;
  }

  @override
  void dispose() {
    _forget();
    super.dispose();
  }

  /// Тень текста движок размывает в точках экрана, а не в логических: ореол повторяет её ширину.
  double _blur(Shadow shade) => shade.blurSigma / _density;

  /// Дальше трёх сигм размытие уже не видно.
  double get _margin => _shades.map(_blur).fold(0.0, math.max) * 3;

  /// Размытому пятну хватает половины чёткости экрана.
  double get _scale => math.max(1, _density / 2);

  @override
  void paint(PaintingContext context, Offset offset) {
    final text = child;
    if (text is RenderParagraph && _shades.isNotEmpty && !size.isEmpty) {
      final now = (text.text, text.textScaler, text.constraints);
      if (_drawn != now) {
        _forget();
        _drawn = now;
        // Пустые строки только держат место.
        if (text.text.toPlainText().trim().isNotEmpty) _picture = _draw(text);
      }
      if (_picture case final picture?) {
        final whole = Size(picture.width.toDouble(), picture.height.toDouble());
        context.canvas.drawImageRect(
          picture,
          Offset.zero & whole,
          (offset - Offset(_margin, _margin)) & whole / _scale,
          Paint()..filterQuality = FilterQuality.low,
        );
      }
    }
    super.paint(context, offset);
  }

  ui.Image _draw(RenderParagraph text) {
    drawings++;
    final area = _margin * 2, recorder = ui.PictureRecorder(), canvas = Canvas(recorder);
    canvas
      ..scale(_scale)
      ..translate(_margin, _margin);
    for (final shade in _shades) {
      final blur = ui.ImageFilter.blur(sigmaX: _blur(shade), sigmaY: _blur(shade), tileMode: TileMode.decal);
      canvas.saveLayer(
        null,
        Paint()
          ..imageFilter = blur
          ..colorFilter = ColorFilter.mode(shade.color, BlendMode.srcIn),
      );
      text.paint(_Sheet(canvas, Offset.zero & size), shade.offset);
      canvas.restore();
    }
    final record = recorder.endRecording();
    final picture = record.toImageSync(((size.width + area) * _scale).ceil(), ((size.height + area) * _scale).ceil());
    record.dispose();
    return picture;
  }
}

/// Отдельный лист вместо экрана: надпись рисуется на нём, чтобы стать ореолом.
class _Sheet extends PaintingContext {
  _Sheet(this.canvas, Rect bounds) : super(ContainerLayer(), bounds);

  @override
  final Canvas canvas;
}
