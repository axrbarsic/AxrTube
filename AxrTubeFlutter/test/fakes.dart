import 'dart:async';
import 'dart:io';

import 'package:axrtube/core/device.dart';
import 'package:axrtube/feed/video.dart';
import 'package:axrtube/look/pictures.dart';
import 'package:axrtube/player/player.dart';
import 'package:axrtube/youtube/player_info.dart';
import 'package:axrtube/youtube/source_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

class FakePlayer implements Player {
  final opened = <String>[], starts = <Duration>[], seeks = <Duration>[], urls = <Uri>[];
  final speeds = <double>[];
  final qualities = <int?>[], sounds = <String?>[];
  final covers = <bool>[];
  int stops = 0, toggles = 0;
  final _states = StreamController<PlayerState>.broadcast(sync: true);
  final turning = StreamController<bool>.broadcast(sync: true);

  void say(PlayerState state) => _states.add(state);

  @override
  Stream<PlayerState> get states => _states.stream;
  @override
  Stream<bool> get turns => turning.stream;
  @override
  Stream<List<double>> get scope => const Stream.empty();
  @override
  Future<void> open(PlayableSource source, {Duration start = Duration.zero, bool hasCover = true}) async {
    covers.add(hasCover);
    opened.add(source.info.videoId);
    urls.add(source.url);
    starts.add(start);
  }

  @override
  Future<void> toggle() async => toggles++;
  @override
  Future<void> stop() async => stops++;
  @override
  Future<void> seek(Duration position) async => seeks.add(position);
  @override
  Future<void> setSpeed(double speed) async => speeds.add(speed);
  @override
  Future<void> setQuality(int? height) async => qualities.add(height);
  @override
  Future<void> setSound(String? language) async => sounds.add(language);
  final words = <String?>[];
  @override
  Future<void> setWords(String? track) async => words.add(track);
  int receiverRetries = 0;
  @override
  Future<bool> chooseReceiver() async => true;
  @override
  Future<void> retryReceiver() async => receiverRetries++;
}

class FakeDevice implements Device {
  @override
  Future<String> network() async => 'en0';
  FakeDevice([this._folder]);

  final Directory? _folder;
  final secrets = <String, String>{};
  final awake = <bool>[];
  final sharing = StreamController<String>.broadcast(sync: true);
  final voices = StreamController<VoiceNews>.broadcast(sync: true);
  final floats = StreamController<bool>.broadcast(sync: true);
  final allowed = <double?>[];
  final shared = <String>[], files = <String, String>{};
  bool unmetered = true, isTv = false;
  final screens = <bool>[];
  @override
  Future<String?> programs() async => null;
  @override
  Future<bool> isTelevision() async => isTv;
  @override
  Future<void> keepScreenOn({required bool isNeeded}) async => screens.add(isNeeded);
  int forwards = 0;
  @override
  Future<void> comeForward() async => forwards++;
  int free = 10 << 30;
  ({int total, int films})? disk;
  @override
  Future<({int total, int films})?> footprint() async => disk;

  @override
  Future<String> folder() async => _folder!.path;
  @override
  Future<int> freeSpace() async => free;
  @override
  Future<bool> isUnmetered() async => unmetered;
  String? vpn;
  @override
  Future<String?> tunnel() async => vpn;
  @override
  Future<String?> readSecret(String name) async => secrets[name];
  @override
  Future<void> writeSecret(String name, String? value) async =>
      value == null ? secrets.remove(name) : secrets[name] = value;
  @override
  Future<void> keepAlive({required bool isNeeded}) async => awake.add(isNeeded);
  @override
  Future<void> openPage(Uri page) async {}
  final installed = <String>[];
  @override
  Future<void> install(String path) async => installed.add(path);
  @override
  Future<List<({int at, String reason})>> exits({required int after}) async => [
    for (final exit in fallen)
      if (exit.at > after) exit,
  ];
  List<({int at, String reason})> fallen = [];
  @override
  Future<List<String>> farewells() async => goodbyes;
  List<String> goodbyes = [];
  @override
  Future<void> shareFiles(List<String> paths) async {}
  @override
  Future<void> share(String text) async => shared.add(text);
  @override
  Future<bool> save(String text, {required String name, required String type}) async {
    files[name] = text;
    return true;
  }

  @override
  Future<String> sha256(String text) async => 'abcdef';
  @override
  Future<void> allowFloating(double? aspect) async => allowed.add(aspect);
  @override
  Future<bool> float() async => true;
  @override
  Stream<bool> get floating => floats.stream;
  @override
  Stream<VoiceNews> voice() => voices.stream;
  @override
  Stream<String> get links => sharing.stream;
}

Directory temporaryFolder() => Directory.systemTemp.createTempSync('axrtube');

Video video(String id, {int seconds = 600, String? title}) => Video(
  id: id,
  title: title ?? 'Ролик $id',
  channel: 'Канал',
  duration: Duration(seconds: seconds),
);

PlayableSource sourceOf(String id, {int size = 100, int itag = 140, List<CaptionTrack> captions = const []}) =>
    PlayableSource(
      info: PlayerInfo(
        videoId: id,
        title: 'Название $id',
        channel: 'Автор',
        duration: const Duration(minutes: 10),
        isLive: false,
        hls: null,
        formats: const [],
        captions: captions,
      ),
      url: Uri.parse('https://media.test/$id?mime=audio/mp4&itag=$itag&clen=$size'),
      agent: 'agent',
      isHls: false,
    );

/// Картинки читаются с настоящего диска, а часы в тестах ненастоящие: даём чтению закончиться.
Future<void> settlePictures(WidgetTester tester) async {
  bool isWaiting() => tester.stateList(find.byType(Picture)).any((state) => (state as SeenPicture).isMissing);
  for (var step = 0; step < 60 && isWaiting(); step++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2)));
    await tester.pump();
  }
}
