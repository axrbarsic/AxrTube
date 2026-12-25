import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:axrtube/app/services.dart';
import 'package:axrtube/settings/settings.dart';
import 'package:axrtube/main.dart';
import 'package:axrtube/player/player.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_tube.dart';
import 'fakes.dart';
import 'fonts.dart';

/// Проходит те же экраны теми же шагами, что образец на Swift (`Tools/twin/donor`), и снимает их для сверки.
/// Запускает это `Tools/twin/compare.sh`; без `TWIN_SHOTS` тест ничего не делает.
void main() {
  final shots = Platform.environment['TWIN_SHOTS'];
  if (shots == null) return test('сверка со Swift запускается отдельно', () {});

  final screens = (jsonDecode(File('../contracts/screens.json').readAsStringSync()) as List)
      .cast<Map<String, Object?>>();
  Map<String, Object?> donor(String name) {
    final file = File('$shots/swift/$name.json');
    return file.existsSync() ? jsonDecode(file.readAsStringSync()) as Map<String, Object?> : const {};
  }

  setUpAll(() async {
    await loadFonts();
    // Для iPhone — шрифт Apple с этого Mac: ширина слов будет та же, что у образца.
    final apple = File('/System/Library/Fonts/SFNS.ttf');
    if (!apple.existsSync()) return;
    for (final family in const [
      '.SF UI Text',
      '.SF UI Display',
      'CupertinoSystemText',
      'CupertinoSystemDisplay',
      '-apple-system',
    ]) {
      await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(apple.readAsBytesSync())))).load();
    }
  });

  testWidgets('экраны для сверки', (tester) async {
    final system = debugDefaultTargetPlatformOverride == TargetPlatform.iOS ? 'ios' : 'android';
    final folders = <Directory>[];
    late FakePlayer player;
    late Services services;
    Future<void> start() async {
      holdsSound = false;
      player = FakePlayer();
      // Настройки прошлых экранов не должны влиять на следующие.
      final folder = temporaryFolder();
      folders.add(folder);
      services = Services(device: FakeDevice(folder), player: player, client: fakeTube, folder: folder);
      await tester.pumpWidget(AxrTubeApp(key: UniqueKey(), services: services));
    }

    final size = donor('home');
    tester.view
      ..devicePixelRatio = 3
      ..physicalSize = Size((size['width'] as num? ?? 390) * 3, (size['height'] as num? ?? 844) * 3)
      ..padding = FakeViewPadding(top: (size['top'] as num? ?? 0) * 3)
      ..viewPadding = FakeViewPadding(top: (size['top'] as num? ?? 0) * 3);
    addTearDown(tester.view.reset);
    final words = tester.ensureSemantics();

    Future<void> rest() async {
      for (var frame = 0; frame < 12; frame++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      if (player.opened.lastOrNull case final id?) {
        player.say(
          PlayerState(
            videoId: id,
            isPlaying: true,
            position: const Duration(seconds: 3),
            buffered: const Duration(minutes: 1),
            duration: const Duration(minutes: 10),
            picture: (texture: 1, aspect: 16 / 9),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> perform(String step, String screen) async {
      final cut = step.indexOf(' '), verb = cut < 0 ? step : step.substring(0, cut), what = step.substring(cut + 1);
      switch (verb) {
        case 'нажать':
          final all = _read(tester);
          // «А|Б»: в версиях одна и та же кнопка может называться по-разному.
          Map<String, Object?>? named(String name) =>
              all.where((seen) => seen['label'] == name).lastOrNull ??
              all.where((seen) => (seen['label']! as String).contains(name)).firstOrNull;
          final found = what.split('|').map(named).nonNulls.firstOrNull;
          if (found == null) {
            debugPrint('[$system/$screen] не нажать «$what»: ${[for (final seen in all.take(40)) seen['label']]}');
            break;
          }
          // Образец снят, пока закачка ждёт очереди: здесь её звук тоже не приходит.
          if (what == 'Сохранить') holdsSound = true;
          final [x, y, w, h] = [
            for (final key in const ['x', 'y', 'w', 'h']) found[key]! as double,
          ];
          await tester.tapAt(Offset(x + w / 2, y + h / 2));
        case 'написать':
          await tester.enterText(find.byType(TextField).last, what);
        case 'листать':
          await tester.dragFrom(const Offset(200, 600), Offset(0, -double.parse(what)));
        case 'назад' || 'свернуть':
          await tester.binding.handlePopRoute();
        case 'тема':
          services.settings.appearance = Appearance.values.byName(what);
        case 'заново':
          await start();
      }
      await rest();
    }

    await start();
    await rest();
    for (final screen in screens) {
      final name = screen['name']! as String;
      for (final step in (screen['steps']! as List).cast<String>()) {
        await perform(step, name);
      }
      await tester.runAsync(() async {
        final view = tester.binding.renderViews.first,
            image = await (view.debugLayer! as OffsetLayer).toImage(view.paintBounds);
        final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        final place = Directory('$shots/$system')..createSync(recursive: true);
        File('${place.path}/$name.png').writeAsBytesSync(png.buffer.asUint8List());
        final area = tester.view.physicalSize / 3;
        final shot = {
          'name': name,
          'width': area.width,
          'height': area.height,
          'items': _read(tester),
          'texts': _texts(tester),
        };
        File('${place.path}/$name.json').writeAsStringSync(const JsonEncoder.withIndent(' ').convert(shot));
      });
    }
    words.dispose();
    await tester.pumpWidget(const SizedBox());
    // Иначе библиотека взялась бы за недокачанное ещё раз через пять минут.
    [for (final video in services.library.waiting) video.id].forEach(services.library.cancel);
    await tester.pump(const Duration(minutes: 1));
    for (final folder in folders) {
      folder.deleteSync(recursive: true);
    }
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS, TargetPlatform.android}));
}

/// Части открытых экранов; закрытые вкладки и страницы не в счёт.
Set<RenderObject> _onScreen(WidgetTester tester) {
  final found = <RenderObject>{};
  void walk(Element element) {
    if (element is RenderObjectElement) found.add(element.renderObject);
    element.debugVisitOnstageChildren(walk);
  }

  walk(tester.binding.rootElement!);
  return found;
}

/// Каждая нарисованная надпись: слова, место, шрифт, жирность и цвет.
List<Map<String, Object?>> _texts(WidgetTester tester) => [
  for (final box in _onScreen(tester))
    if (box case RenderParagraph(hasSize: true) || RenderEditable(hasSize: true))
      if (box is RenderBox)
        if ((box is RenderParagraph ? box.text : (box as RenderEditable).text!) case final text)
          if (_style(text) case final style? when text.toPlainText(includePlaceholders: false).trim().isNotEmpty)
            if (MatrixUtils.transformRect(box.getTransformTo(null), _inked(box)) case final place)
              {
                'text': text.toPlainText(includePlaceholders: false, includeSemanticsLabels: false).trim(),
                // Размер, который просили: узкую надпись обе версии сжимают сами.
                'size': style.fontSize ?? 14,
                'weight': (style.fontWeight ?? FontWeight.normal).value,
                'ink': [
                  for (final part in [style.color!.r, style.color!.g, style.color!.b]) (part * 255).round(),
                ],
                'alpha': style.color!.a,
                'x': place.left, 'y': place.top, 'w': place.width, 'h': place.height, //
              },
];

/// Место самих букв: абзац бывает шире своих слов.
Rect _inked(RenderBox box) {
  if (box is! RenderParagraph) return Offset.zero & box.size;
  final lines = box.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: box.text.toPlainText().length));
  final words = lines.map((line) => line.toRect()).fold<Rect?>(null, (all, line) => all?.expandToInclude(line) ?? line);
  return words ?? Offset.zero & box.size;
}

/// Оформление первого куска, у которого есть слова; значки, нарисованные шрифтом, надписями не считаются.
TextStyle? _style(InlineSpan text, [TextStyle? outer]) {
  final style = outer?.merge(text.style) ?? text.style ?? const TextStyle();
  if (text is! TextSpan || (style.fontFamily ?? '').contains('Icons')) return null;
  if ((text.text ?? '').trim().isNotEmpty) return style.color == null ? null : style;
  return text.children?.map((part) => _style(part, style)).nonNulls.firstOrNull;
}

/// То, что читает экранный диктор: подпись, кнопка ли это и место. Верхние экраны закрывают нижние.
List<Map<String, Object?>> _read(WidgetTester tester) {
  final found = <Map<String, Object?>>[],
      screen = Offset.zero & (tester.view.physicalSize / tester.view.devicePixelRatio);
  void walk(SemanticsNode node, Matrix4 to) {
    final here = node.transform == null ? to : to.multiplied(node.transform!);
    if (node.isInvisible || node.flagsCollection.isHidden) return;
    final data = node.getSemanticsData(), place = MatrixUtils.transformRect(here, node.rect);
    final label = [data.label, if (data.label.isEmpty) data.tooltip].join().replaceAll('\n', ', ');
    if (label.isNotEmpty && place.overlaps(screen)) {
      final isButton = data.hasAction(ui.SemanticsAction.tap) || data.flagsCollection.isButton;
      found.add({
        'label': label, 'value': data.value, 'isButton': isButton, //
        'x': place.left, 'y': place.top, 'w': place.width, 'h': place.height,
      });
    }
    node.debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder).forEach((child) => walk(child, here));
  }

  final root = tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!;
  // Корень уже умножен на плотность экрана.
  walk(root, Matrix4.diagonal3Values(1 / tester.view.devicePixelRatio, 1 / tester.view.devicePixelRatio, 1));
  return found;
}
