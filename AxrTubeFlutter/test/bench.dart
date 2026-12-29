import 'dart:io';

import 'package:axrtube/app/services.dart';
import 'package:axrtube/feed/video_card.dart';
import 'package:axrtube/main.dart';
import 'package:axrtube/player/playback.dart';
import 'package:axrtube/player/player.dart';
import 'package:axrtube/sense/touch_sense.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fake_tube.dart';
import 'fakes.dart';
import 'torrents_test.dart' show PaperTorrents;

/// Настоящее приложение на столе: телефон, боевой режим или Mac, со входом в аккаунт и YouTube понарошку.
class Bench {
  Bench(this.tester, {this.isDesk = false, this.isCombat = false, this.isLight = false});

  final WidgetTester tester;
  final bool isDesk, isCombat, isLight;
  final folder = temporaryFolder(), player = FakePlayer(), sent = <String>[];
  late final Services services;
  final sense = TouchSense();

  Future<http.Response> _answer(http.Request request) async {
    final path = request.url.path;
    if (request.url.host == 'oauth2.googleapis.com') return http.Response('{"access_token":"a"}', 200);
    if (path.contains('/like/') || path.contains('/subscription/') || path.contains('edit_playlist')) {
      sent.add(path.split('/v1/').last);
      return http.Response('{}', 200);
    }
    final copy = http.Request(request.method, request.url)
      ..headers.addAll(request.headers)
      ..bodyBytes = request.bodyBytes;
    return http.Response.fromStream(await fakeTube.send(copy));
  }

  Future<void> start() async {
    tester.view.devicePixelRatio = isDesk ? 1 : 3;
    tester.view.physicalSize = isDesk ? const Size(1280, 820) : const Size(1320, 2868);
    tester.platformDispatcher.platformBrightnessTestValue = isLight ? Brightness.light : Brightness.dark;
    final device = FakeDevice(folder)..secrets['refresh'] = 'мой';
    services = Services(device: device, player: player, client: MockClient(_answer), folder: folder)..isDesk = isDesk;
    await services.account.restore();
    services.settings.combatMode = isCombat;
    if (isDesk) services.openShop(PaperTorrents());
    await tester.pumpWidget(AxrTubeApp(services: services));
    await rest(6);
    tester.binding.defaultBinaryMessenger.allMessagesHandler = (channel, handler, message) {
      final isTouch =
          channel == 'flutter/platform' &&
          const JSONMethodCodec().decodeMethodCall(message).method.startsWith('Haptic');
      if (!isTouch && channel != 'flutter/accessibility' && channel != 'flutter/mousecursor') calls++;
      // Окна Mac на столе нет: отвечаем за него.
      if (handler == null && channel.startsWith('axrtube/')) {
        return Future.value(const StandardMethodCodec().encodeSuccessEnvelope(null));
      }
      return handler?.call(message);
    };
    sense.start();
  }

  Future<void> rest([int quarters = 4]) async {
    for (var step = 0; step < quarters; step++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> openVideo() async {
    await tester.tap(find.byType(VideoCard).first);
    await rest(6);
    player.say(
      PlayerState(
        videoId: services.playback.current!.id,
        isPlaying: true,
        position: const Duration(seconds: 100),
        duration: const Duration(minutes: 10),
        picture: services.playback.withPicture ? (texture: 1, aspect: 1.7) : null,
      ),
    );
    await rest();
  }

  /// Видимая часть: уехавшее за край списка не в счёт.
  static Rect _seen(RenderBox box) {
    var rect = MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
    for (RenderObject? above = box.parent; above != null; above = above.parent) {
      if (above is RenderBox && (above is RenderAbstractViewport || above is RenderClipRect)) {
        rect = rect.intersect(MatrixUtils.transformRect(above.getTransformTo(null), Offset.zero & above.size));
      }
    }
    return rect;
  }

  /// Всё, что можно нажать, в порядке на экране.
  List<({RenderBox box, Rect place, String name})> buttons() {
    final found = <({RenderBox box, Rect place, String name})>[];
    final screen = Offset.zero & (tester.view.physicalSize / tester.view.devicePixelRatio);
    void visit(Element element) {
      // Спрятанные кнопки плеера касаний не ждут.
      if (element.widget case IgnorePointer(ignoring: true)) return;
      if (element.renderObject case final RenderBox box
          when element is RenderObjectElement && box.attached && box.hasSize && TouchSense.canPress(box)) {
        final real = _seen(box).intersect(screen);
        final words = StringBuffer();
        void read(Element child) {
          if (child.widget case Semantics(:final properties) when properties.label != null) {
            words.write('${properties.label} ');
          }
          if (child.widget case Tooltip(:final message?)) words.write('$message ');
          if (child.widget case Text(:final data?)) words.write('$data ');
          child.visitChildren(read);
        }

        element.visitAncestorElements((above) {
          if (above.widget case Semantics(:final properties) when properties.label != null) {
            words.write('${properties.label} ');
          }
          return above.renderObject is RenderBox && (above.renderObject! as RenderBox).size == box.size;
        });
        read(element);
        final name = '$words'.replaceAll('\n', ' ').trim();
        if (real.width > 20 && real.height > 20 && real.height < 300 && !found.any((one) => one.place == real)) {
          found.add((box: box, place: real, name: name.length > 50 ? name.substring(0, 50) : name));
        }
      }
      element.debugVisitOnstageChildren(visit);
    }

    WidgetsBinding.instance.rootElement!.debugVisitOnstageChildren(visit);
    return found;
  }

  /// Дойдёт ли касание этой точки до кнопки.
  bool reaches(RenderBox box, Offset point) {
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(result, point, tester.view.viewId);
    return result.path.any((entry) => entry.target == box);
  }

  /// Что сделало приложение: команды плееру и телефону, настройки, запросы к YouTube.
  String get deeds => [
    player.toggles,
    player.seeks,
    player.speeds,
    player.opened,
    calls,
    sent,
    (services.device as FakeDevice).shared,
    for (final file in folder.listSync().whereType<File>()) file.readAsStringSync(),
  ].join();

  int calls = 0;

  Future<void> close() async {
    sense.stop();
    tester.binding.defaultBinaryMessenger.allMessagesHandler = null;
    await tester.pumpWidget(const SizedBox());
    services.library.dispose();
    await rest(40);
    services.playback.dispose();
    tester.view.reset();
    tester.platformDispatcher.clearPlatformBrightnessTestValue();
    folder.deleteSync(recursive: true);
  }
}
