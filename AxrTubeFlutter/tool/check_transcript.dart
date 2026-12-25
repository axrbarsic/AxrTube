// Живая проверка без телефона: приходит ли стенограмма через панель сайта.
import 'dart:io';

import 'package:axrtube/transcript/transcript_panel.dart';
import 'package:axrtube/youtube/errors.dart';
import 'package:axrtube/youtube/innertube.dart';
import 'package:http/http.dart' as http;

Future<void> main(List<String> ids) async {
  final client = http.Client(), tube = InnerTube(client);
  for (final id in ids.isEmpty ? const ['aircAruvnKk', 'ExldErbvP7A', 'Md0lnaujjp0'] : ids) {
    try {
      final cues = await TranscriptPanel.load(tube, id, 'ru');
      stdout.writeln('$id: реплик ${cues.length}, последняя в ${cues.lastOrNull?.start}');
    } on TubeError catch (error) {
      stdout.writeln('$id: $error');
    }
  }
  client.close();
}
