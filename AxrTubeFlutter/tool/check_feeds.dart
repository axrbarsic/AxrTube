// Живая проверка без телефона: поиск, похожие, подсказки и субтитры.
import 'dart:convert';
import 'dart:io';

import 'package:axrtube/channel/channels.dart';
import 'package:axrtube/feed/feeds.dart';
import 'package:axrtube/feed/search_filter.dart';
import 'package:axrtube/feed/video.dart';
import 'package:axrtube/rss/rss_reader.dart';
import 'package:axrtube/transcript/web_vtt.dart';
import 'package:axrtube/watch/comments.dart';
import 'package:axrtube/watch/watch_page.dart';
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
    final page = await WatchPages(tube).of(id);
    show('Похожие', VideoPage(page.related));
    stdout.writeln(
      'Страница: ${page.channel} ${page.channelId} | ${page.subscribers} | лайков ${page.likes} | ${page.views} | '
      '${page.published} | глав ${page.chapters.length} | описание ${page.description?.length} | ${page.picture}',
    );
    show('Поиск с фильтром', await feeds.search(query, filter: const SearchFilter(length: SearchLength.long)));
    final channels = Channels(tube);
    for (final channel in await channels.search('рбк')) {
      stdout.writeln('Канал: ${channel.title} ${channel.id} | ${channel.about} | ${channel.picture}');
    }
    final (channel, videos) = await channels.open(page.channelId!);
    show('Канал ${channel.title} (${channel.about})', videos);
    show('Shorts канала', await channels.shorts(channel.id));
    final comments = await Comments(tube).of(id);
    stdout.writeln('Комментарии: ${comments.comments.length}, порядков ${comments.orders.length}');
    for (final comment in comments.comments.take(2)) {
      stdout.writeln('  ${comment.author} | ${comment.likes} | ${comment.text.split('\n').first}');
    }
    final rss = await client.get(Uri.https('www.youtube.com', '/feeds/videos.xml', {'channel_id': channel.id}));
    final (title, entries) = RssReader.read(utf8.decode(rss.bodyBytes), channel.id, DateTime.now());
    show('RSS $title', VideoPage([for (final entry in entries) entry.video]));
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
