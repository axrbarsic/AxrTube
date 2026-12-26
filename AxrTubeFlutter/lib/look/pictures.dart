import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../app/services.dart';
import 'look.dart';

/// Картинка, о которой самоконтроль может спросить, видна ли она человеку.
abstract interface class SeenPicture {
  /// Должна быть на экране, но её нет: ещё грузится или не загрузилась.
  bool get isMissing;
}

/// Картинка из сети с запасными адресами: не загрузилась одна — пробуем следующую. Не загрузилась ни одна —
/// значит, пропала сеть: пробуем все снова, пока карточка на экране.
class Picture extends StatefulWidget {
  const Picture(this.links, {this.isCover = false, this.placeholder, super.key});

  final List<Uri> links;

  /// Обложка ролика: в «Матрице» она становится зелёной.
  final bool isCover;
  final Widget? placeholder;

  @override
  State<Picture> createState() => _PictureState();
}

class _PictureState extends State<Picture> implements SeenPicture {
  static const _pauses = [1, 3, 5, 10, 20, 40, 60];

  int _place = 0, _tries = 0;
  bool _isShown = false;
  Timer? _again;

  @override
  bool get isMissing => !_isShown && !widget.links.every(Scope.of(context).pictures.isGone);

  @override
  void didUpdateWidget(Picture old) {
    super.didUpdateWidget(old);
    if (old.links.firstOrNull == widget.links.firstOrNull) return;
    _again?.cancel();
    _place = _tries = 0;
    _isShown = false;
  }

  @override
  void dispose() {
    _again?.cancel();
    super.dispose();
  }

  void _failed(Uri link) {
    if (!mounted || _place >= widget.links.length || widget.links[_place] != link) return;
    setState(() => _place++);
    if (_place < widget.links.length || !isMissing) return;
    final pause = _pauses[_tries.clamp(0, _pauses.length - 1)];
    _tries++;
    _again = Timer(Duration(seconds: pause), () => setState(() => _place = 0));
  }

  @override
  Widget build(BuildContext context) {
    final empty =
        widget.placeholder ??
        (widget.isCover ? ColoredBox(color: Look.of(context).emptyCover) : const SizedBox.expand());
    if (_place >= widget.links.length) return empty;
    final link = widget.links[_place];
    return LayoutBuilder(
      builder: (context, size) {
        // Полный размер списку не нужен, а память занимает.
        final width = size.maxWidth.isFinite
            ? (size.maxWidth * MediaQuery.devicePixelRatioOf(context)).round().clamp(1, 1280)
            : null;
        return Image(
          key: ValueKey(link),
          image: ResizeImage.resizeIfNeeded(width, null, Scope.of(context).pictures.of(link)),
          fit: BoxFit.cover,
          width: size.maxWidth.isFinite ? size.maxWidth : null,
          height: size.maxHeight.isFinite ? size.maxHeight : null,
          gaplessPlayback: true,
          // Описание у карточки своё, картинке оно не нужно.
          excludeFromSemantics: true,
          frameBuilder: (_, child, frame, wasReady) {
            _isShown = frame != null;
            final shown = widget.isCover && Look.of(context).hasGreenCovers ? _Green(child: child) : child;
            return Stack(
              fit: StackFit.passthrough,
              children: [
                if (frame == null) empty,
                AnimatedOpacity(
                  opacity: frame == null ? 0 : 1,
                  duration: wasReady ? Duration.zero : const Duration(milliseconds: 180),
                  child: shown,
                ),
              ],
            );
          },
          errorBuilder: (_, _, _) {
            WidgetsBinding.instance.addPostFrameCallback((_) => _failed(link));
            return empty;
          },
        );
      },
    );
  }
}

/// Чёрно-белая картинка чуть контрастнее, умноженная на зелёный.
class _Green extends StatelessWidget {
  const _Green({required this.child});

  final Widget child;

  static const _contrast = 1.06, _shift = 127.5 * (1 - _contrast);
  static List<double> _row(double tint) => [
    0.2126 * _contrast * tint, 0.7152 * _contrast * tint, 0.0722 * _contrast * tint, 0, _shift * tint, //
  ];
  static final _filter = ColorFilter.matrix([..._row(0.76), ..._row(1), ..._row(0.82), 0, 0, 0, 1, 0]);

  @override
  Widget build(BuildContext context) => switch (child) {
    // Сразу зелёной картинка рисуется за один проход, а [ColorFiltered] каждый кадр заводит для неё отдельный слой.
    RawImage(:final image?, :final width?, :final height?, :final filterQuality) => CustomPaint(
      size: Size(width, height),
      painter: _GreenPainter(image, filterQuality),
    ),
    _ => ColorFiltered(colorFilter: _filter, child: child),
  };
}

class _GreenPainter extends CustomPainter {
  const _GreenPainter(this.image, this.quality);

  final ui.Image image;
  final FilterQuality quality;

  @override
  void paint(Canvas canvas, Size size) => paintImage(
    canvas: canvas,
    rect: Offset.zero & size,
    image: image,
    fit: BoxFit.cover,
    colorFilter: _Green._filter,
    filterQuality: quality,
  );

  @override
  bool shouldRepaint(_GreenPainter old) => old.image != image || old.quality != quality;
}

/// Круглая картинка канала, а пока её нет — первая буква на цветном круге.
class Avatar extends StatelessWidget {
  const Avatar({required this.title, required this.size, this.link, super.key});

  final String title;
  final double size;
  final Uri? link;

  @override
  Widget build(BuildContext context) {
    final letter = title.characters.firstOrNull?.toUpperCase() ?? '';
    final empty = ColoredBox(
      color: Look.avatar(title),
      child: Center(
        child: Text(
          letter,
          style: TextStyle(fontSize: size * 0.45, fontWeight: FontWeight.w500, color: Colors.white, height: 1),
        ),
      ),
    );
    return ClipOval(
      child: SizedBox.square(
        dimension: size,
        child: Picture([?link], placeholder: empty),
      ),
    );
  }
}
