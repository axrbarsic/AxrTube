import 'package:flutter/material.dart';

import '../app/services.dart';
import 'look.dart';

/// Картинка из сети с запасными адресами: не загрузилась одна — пробуем следующую.
class Picture extends StatefulWidget {
  const Picture(this.links, {this.isCover = false, this.placeholder, super.key});

  final List<Uri> links;

  /// Обложка ролика: в «Матрице» она становится зелёной.
  final bool isCover;
  final Widget? placeholder;

  @override
  State<Picture> createState() => _PictureState();
}

class _PictureState extends State<Picture> {
  int _place = 0;

  @override
  void didUpdateWidget(Picture old) {
    super.didUpdateWidget(old);
    if (old.links.firstOrNull != widget.links.firstOrNull) _place = 0;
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
          color: null,
          frameBuilder: (_, child, frame, wasReady) {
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
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _place < widget.links.length && widget.links[_place] == link) setState(() => _place++);
            });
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
  Widget build(BuildContext context) => ColorFiltered(colorFilter: _filter, child: child);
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
