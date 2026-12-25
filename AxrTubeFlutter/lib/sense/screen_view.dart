import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../look/native_view.dart';
import '../look/pictures.dart';

/// Надпись на экране и её место.
typedef SeenText = ({String text, Rect place});

/// Что не так на экране и сколько это можно терпеть.
typedef Oddity = ({String what, String where, Duration patience});

/// Экран глазами человека: что на нём видно прямо сейчас. Ничего не знает о том, какой это экран, поэтому
/// замечает и то, о чём никто заранее не подумал.
class ScreenView {
  ScreenView._(this._screen);

  static const _soon = Duration(seconds: 3), _wait = Duration(seconds: 12);

  /// Длинные названия обрезать можно, короткие надписи и кнопки — нет.
  static const _shortest = 18;

  final Rect _screen;
  final texts = <SeenText>[];
  final _oddities = <Oddity>[];
  final _marks = <Object?>[];
  final _spinners = <Rect>[];
  int _pictures = 0, _missing = 0;
  bool _hasBigSign = false;

  /// Пустое поле ввода: экран ждёт человека, а не наоборот.
  bool _isAsking = false;

  /// Внутри того, что листается вбок, уходить за край — нормально.
  int _sideways = 0;

  static ScreenView look(Element root, Size size) {
    final view = ScreenView._(Offset.zero & size);
    root.debugVisitOnstageChildren(view._visit);
    return view;
  }

  /// Слепок для сравнения «до и после нажатия». Цифры не входят: часы идут и сами.
  int get print => Object.hashAll(_marks);

  /// По этим словам в журнале понятно, какой экран был открыт.
  String get title => texts
      .map((seen) => seen.text)
      .where((text) => text.length > 2)
      .take(4)
      .map(_short)
      .map((text) => '«$text»')
      .join(', ');

  List<Oddity> get oddities => [
    ..._oddities,
    if (_spinners.firstOrNull case final place?)
      (what: 'загрузка крутится и не кончается', where: 'около «${_nearest(place)}»', patience: _wait),
    if (_missing > 0) (what: 'картинки не загрузились', where: '$_missing из $_pictures', patience: _wait),
    if (_isEmpty) (what: 'посередине экрана пусто', where: '', patience: const Duration(seconds: 6)),
  ];

  /// Ни слова, ни картинки, ни загрузки там, где обычно содержимое.
  bool get _isEmpty {
    if (_pictures > 0 || _spinners.isNotEmpty || _isAsking || _hasBigSign) return false;
    final middle = Rect.fromLTRB(0, _screen.height * 0.15, _screen.width, _screen.height * 0.8);
    return !texts.any((seen) => seen.place.overlaps(middle));
  }

  String _nearest(Rect place) {
    double far(SeenText seen) => (seen.place.center - place.center).distance;
    return texts.isEmpty ? '?' : _short(texts.reduce((a, b) => far(a) <= far(b) ? a : b).text);
  }

  void _visit(Element element) {
    final widget = element.widget;
    if (widget is Opacity && widget.opacity == 0 || widget is AnimatedOpacity && widget.opacity == 0) return;
    if (widget is Visibility && !widget.visible) return;
    if (widget is EditableText && widget.controller.text.isEmpty) _isAsking = true;
    if (widget is Switch) _marks.add(widget.value);
    if (widget is Icon) _marks.add((widget.icon?.codePoint, widget.color));
    if (widget is Semantics) _marks.add((widget.properties.selected, widget.properties.toggled));
    if (widget is ProgressIndicator && widget.value == null) {
      if (_place(element.renderObject) case final place?) _spinners.add(place);
      return;
    }
    // Видео и эффекты рисует система: что внутри, отсюда не видно, за ними следит сам плеер.
    if (widget is NativeView) {
      if (_place(element.renderObject) != null) _pictures++;
      return;
    }
    // Незагруженная картинка прозрачна или заменена заглушкой: сама она знает о себе лучше.
    if (element case StatefulElement(state: final SeenPicture picture)) {
      if (_place(element.renderObject) == null) return;
      _pictures++;
      if (picture.isMissing) _missing++;
      return;
    }
    if (widget is ErrorWidget) _oddities.add((what: 'часть экрана сломалась', where: '', patience: Duration.zero));
    if (element is RenderObjectElement) _render(element.renderObject);
    final isSideways = widget is Viewport && axisDirectionToAxis(widget.axisDirection) == Axis.horizontal;
    if (isSideways) _sideways++;
    element.debugVisitOnstageChildren(_visit);
    if (isSideways) _sideways--;
  }

  void _render(RenderObject object) {
    switch (object) {
      case RenderParagraph():
        final text = object.text.toPlainText(includeSemanticsLabels: false, includePlaceholders: false).trim();
        final place = text.isEmpty ? null : _place(object);
        if (place == null) return;
        if (_isSymbol(text)) {
          // Крупный значок посередине, например «играть» на паузе, — тоже содержимое.
          if (place.height >= 48) _hasBigSign = true;
          return;
        }
        texts.add((text: text, place: place));
        _marks.add((text.replaceAll(_digits, ''), object.text.style?.color));
        _checkFrame(object, text, place);
        if (oddityIn(text) case final what?) _oddities.add((what: what, where: '«${_short(text)}»', patience: _soon));
      case RenderImage():
        if (_place(object) == null) return;
        _pictures++;
        if (object.image == null) _missing++;
      case RenderSemanticsGestureHandler() when object.onTap != null:
        _checkReach(object);
      case RenderFlex() when object.clipBehavior == Clip.none:
        _checkEdges(object);
      default:
    }
  }

  /// Сколько надписи должно остаться, чтобы её ещё можно было прочесть: имена каналов обрезать можно.
  static const _readable = 0.85;

  /// Надпись, которую не прочитать: ушла за край, не поместилась по высоте или короткая и всё равно обрезана.
  void _checkFrame(RenderParagraph paragraph, String text, Rect place) {
    final isOut = _sideways == 0 && (place.left < -1 || place.right > _screen.right + 1);
    final isLow = paragraph.textSize.height > paragraph.size.height + 1;
    final isCut =
        paragraph.didExceedMaxLines &&
        text.length <= _shortest &&
        paragraph.size.width < paragraph.getMaxIntrinsicWidth(double.infinity) * _readable;
    final what = isOut
        ? 'надпись ушла за край экрана'
        : isLow
        ? 'надпись не помещается по высоте'
        : isCut
        ? 'короткая надпись обрезана'
        : null;
    if (what != null) _oddities.add((what: what, where: '«${_short(text)}»', patience: _soon));
  }

  /// Кнопка, до части которой не дотянуться.
  void _checkReach(RenderBox button) {
    final place = _place(button);
    if (place == null || _sideways > 0 || place.width > _screen.width) return;
    if (place.left >= -1 && place.right <= _screen.right + 1) return;
    final name = texts.where((seen) => seen.place.overlaps(place)).lastOrNull?.text ?? '?';
    _oddities.add((what: 'кнопка ушла за край экрана', where: 'около «${_short(name)}»', patience: _soon));
  }

  /// В готовой сборке Flutter молчит о том, что содержимое не поместилось.
  void _checkEdges(RenderFlex flex) {
    if (!flex.hasSize || _place(flex) == null) return;
    var extra = 0.0;
    flex.visitChildren((child) {
      if (child is! RenderBox || !child.hasSize || child.size.isEmpty) return;
      final from = (child.parentData! as FlexParentData).offset;
      final over = flex.direction == Axis.vertical
          ? from.dy + child.size.height - flex.size.height
          : from.dx + child.size.width - flex.size.width;
      if (over > extra) extra = over;
    });
    if (extra <= 1) return;
    final place = _place(flex)!, near = texts.where((seen) => seen.place.overlaps(place)).firstOrNull;
    _oddities.add((
      what: 'содержимое не помещается',
      where: 'на ${extra.round()} точек, около «${_short(near?.text ?? '?')}»',
      patience: _soon,
    ));
  }

  /// Место на экране; `null`, если отсюда ничего не видно.
  Rect? _place(RenderObject? object) {
    if (object is! RenderBox || !object.attached || !object.hasSize || object.size.isEmpty) return null;
    final seen = MatrixUtils.transformRect(object.getTransformTo(null), Offset.zero & object.size);
    return seen.overlaps(_screen) ? seen : null;
  }

  static final _digits = RegExp(r'\d+');
  static final _broken = RegExp(
    r"^(null|NaN|Infinity)$|Instance of '|Exception:|Error:|NSURLError|\bnull (просмотр|подписчик|мин|с\b)",
  );

  /// Служебные слова YouTube. Названия роликов бывают на любом языке, поэтому ловятся только целые надписи.
  static final _english = RegExp(
    r'^(streamed |premiered )?\d+ (second|minute|hour|day|week|month|year)s? ago$'
    r'|^[\d.,]+\s?[kmb]? (views?|subscribers?|videos?|watching)( now)?$'
    r'|^(no views|sign in|try again|video unavailable|private video|something went wrong)\b'
    r'|not a bot|^join this channel|^this (video|live event|content) (is|has|was)\b',
    caseSensitive: false,
  );

  /// Чего человек видеть не должен ни на каком экране.
  static String? oddityIn(String text) {
    if (_broken.hasMatch(text)) return 'вместо слов техническая запись';
    if (_english.hasMatch(text)) return 'надпись YouTube осталась английской';
    return null;
  }

  /// Значки — тоже текст, но из своей области шрифта.
  static bool _isSymbol(String text) => text.length <= 2 && text.runes.first >= 0xE000;

  static String _short(String text) => text.length > 40 ? '${text.substring(0, 40)}…' : text;
}
