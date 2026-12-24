// Живая проверка без телефона: находит источник ролика и показывает, что ответил YouTube.
import 'dart:io';

import 'package:axrtube/account/device_sign_in.dart';
import 'package:axrtube/youtube/innertube.dart';
import 'package:axrtube/youtube/source_resolver.dart';
import 'package:axrtube/youtube/video_link.dart';
import 'package:http/http.dart' as http;

Future<void> main(List<String> arguments) async {
  final client = http.Client();
  try {
    final resolver = SourceResolver(InnerTube(client), client);
    for (final input in arguments.where((argument) => argument != '--code')) {
      final id = videoIdFrom(input);
      if (id == null) {
        stderr.writeln('Не ссылка YouTube: $input');
        continue;
      }
      for (final audioOnly in [false, true]) {
        final clock = Stopwatch()..start();
        try {
          final source = await resolver.resolve(id, audioOnly: audioOnly);
          final kind = source.isHls ? 'HLS' : 'файл';
          stdout.writeln(
            '$id ${audioOnly ? 'звук' : 'видео'}: $kind за ${clock.elapsedMilliseconds} мс, '
            '«${source.info.title}», ${source.info.duration}, дорожек ${source.info.formats.length}',
          );
        } on Exception catch (error) {
          stdout.writeln('$id ${audioOnly ? 'звук' : 'видео'}: $error');
        }
      }
    }
    if (arguments.contains('--code')) {
      final code = await DeviceSignIn(client).requestCode();
      stdout.writeln('Код для входа выдан, страница ${code.page}');
    }
  } finally {
    client.close();
  }
}
