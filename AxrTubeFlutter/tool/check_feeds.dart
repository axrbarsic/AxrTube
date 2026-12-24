// Живая проверка без телефона: поиск, похожие, подсказки и субтитры.
import 'dart:io';

import 'package:axrtube/feed/feeds.dart';
import 'package:axrtube/feed/video.dart';
import 'package:axrtube/transcript/web_vtt.dart';
import 'package:axrtube/youtube/innertube.dart';
import 'package:axrtube/youtube/source_resolver.dart';
import 'package:http/http.dart' as http;

Future<void> main(List<String> arguments) async {
  final client = http.Client();
  final tube = InnerTube(client), feeds = Feeds(tube);
  void show(String name, VideoPage page) {
    stdout.writeln('$name: ${page.videos.length}, дальше ${page.next == null ? 'нет' : 'есть'}');
    for (final video in page.videos.take(3)) {
      stdout.writeln('  ${video.title} | ${video.channel} | ${video.duration} | ${video.views} | ${video.published}');
    }
  }

  try {
    final query = arguments.firstOrNull ?? 'джаз для работы';
    stdout.writeln('Подсказки: ${(await feeds.suggestions(query)).take(4).join(', ')}');
    final found = await feeds.search(query);
    show('Поиск', found);
    if (found.next case final next?) show('Вторая страница', await feeds.search(query, after: next));
    const id = 'dQw4w9WgXcQ';
    show('Похожие', await feeds.related(id));
    final source = await SourceResolver(tube, client).resolve(id, audioOnly: true);
    final tracks = source.info.captions;
    stdout.writeln('Субтитры: ${tracks.map((track) => '${track.language}${track.isRecognized ? '*' : ''}').join(' ')}');
    if (tracks.isNotEmpty) {
      final cues = WebVtt.read(await tube.page(tracks.first.url) ?? '');
      stdout.writeln('Реплик ${cues.length}, первая «${cues.firstOrNull?.text}»');
    }
  } finally {
    client.close();
  }
}
