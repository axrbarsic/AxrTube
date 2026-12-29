import 'dart:convert';
import 'dart:io';

import 'package:axrtube/cinema/cinema.dart';
import 'package:axrtube/core/saved_map.dart';
import 'package:axrtube/torrents/torrent.dart';
import 'package:axrtube/torrents/torrents.dart';
import 'package:axrtube/tv/tv_films.dart';
import 'package:axrtube/tv/tv_host.dart';
import 'package:axrtube/tv/tv_ticket.dart';
import 'package:flutter_test/flutter_test.dart';

import 'cinema_test.dart' show PaperLink;
import 'fakes.dart';
import 'neighbours_test.dart' show hash;
import 'tv_test.dart' show Room;

const _hash = '20ad823c0cc00c18ca08744f121e4daa49633e69';

/// Движок телевизора: помнит, что открывали и что стёрли.
class TvTorrents extends Torrents {
  @override
  final all = <Torrent>[];
  final asked = <String>[], removed = <String>[], resumed = <String>[];

  static Torrent series(String id) => Torrent(id, 'Сериал', [
    for (var index = 0; index < 3; index++) (index: index, name: 'S01E0${index + 1}.mkv', folder: '', size: 100),
  ]);

  @override
  bool get canStream => true;
  @override
  Uri locate(Uri uri) => Uri.parse('http://axr:x@127.0.0.1:5/${uri.path}');
  @override
  Future<void> start() async {}
  @override
  Future<Torrent> add(List<int> what) async {
    asked.add(utf8.decode(what));
    all.add(series(_hash));
    return all.last;
  }

  @override
  Future<void> choose(Torrent torrent, Set<int> files) async {}
  @override
  Future<void> resume(Torrent torrent) async => resumed.add(torrent.id);
  @override
  Future<void> pause(Torrent torrent) async {}
  @override
  Future<void> remove(Torrent torrent, {required bool withFiles}) async {
    removed.add(torrent.id);
    all.remove(torrent);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Map<String, Object?> video(String id) => {'id': id, 'title': id};
  const way = (trackers: ['udp://t.example:1/announce'], peers: ['10.1.1.1:5000']);
  final ticket = TvTicket(_hash, const {'film-a': 1, 'film-b': 2}, way);

  /// Телевизор, на котором вошли в тот же аккаунт.
  Future<Room> home() async {
    final tv = Room(isTv: true);
    tv.device.secrets['refresh'] = 'r';
    await tv.services.account.restore();
    tv.services.memory['accountKey'] = 'общий';
    return tv;
  }

  test('записка читается обратно, а чужая и битая нет', () {
    final again = TvTicket.read((jsonDecode(jsonEncode(ticket.toMap())) as Map).cast<String, Object?>())!;
    expect((again.hash, again.magnet), (_hash, ticket.magnet));
    expect(again.files, ticket.files);
    expect(Uri.parse(again.magnet).queryParametersAll['x.pe'], way.peers);
    expect(again.needsVpn, isTrue);
    final bare = TvTicket(_hash, const {'film-a': 1}, way, needsVpn: false);
    expect(TvTicket.read(bare.toMap())!.needsVpn, isFalse);
    expect(TvTicket.read({'torrent': '../../etc', 'files': <String, Object?>{}}), isNull);
    expect(TvTicket.read({'address': '10.0.0.7'}), isNull);
    expect(TvTicket.read(null), isNull);
  });

  test('телевизор сам открывает раздачу, прежнюю стирает и дальше идёт по сериям', () async {
    final tv = await home(), torrents = TvTorrents()..all.add(TvTorrents.series('старая'));
    final cinema = tv.services.cinema;
    tv.services.tvFilms = TvFilms(torrents, cinema);
    await tv.services.tvHost.obey({
      'do': 'film',
      'claims': true,
      'hand': 'телефон',
      'video': video('film-a'),
      'at': 60000,
      'film': await cinema.hide(ticket.toMap()),
      'next': [video('film-b'), video('чужой')],
    });
    await pumpEventQueue();
    expect(tv.services.playback.problem, isNull);
    expect(torrents.removed, ['старая']);
    expect(torrents.asked.single, contains(_hash));
    expect(torrents.resumed, [_hash]);
    expect('${cinema.source('film-a').url}', 'http://axr:x@127.0.0.1:5/$_hash/1');
    expect([for (final one in tv.services.playback.queue.videos) one.id], ['film-a', 'film-b']);

    await tv.services.playback.next();
    await pumpEventQueue();
    expect(tv.services.playback.current?.id, 'film-b');
    expect(torrents.asked.length, 1);
  });

  test('о раздаче телевизор рассказывает любому своему телефону и пульт при этом не отдаёт', () async {
    final tv = await home(), host = TvHost(tv.services.playback, cinema: tv.services.cinema);
    expect(await host.obey({'do': 'pulse', 'hand': 'гость'}), {'pulse': null});
    host.pulse = () async => {'part': 0.5, 'size': 9};
    expect(await host.obey({'do': 'pulse', 'hand': 'гость'}), {
      'pulse': {'part': 0.5, 'size': 9},
    });
    expect((await host.obey({'do': 'look', 'hand': 'гость'}))! as Map, containsPair('whose', 'none'));
  });

  test('записку с чужим ключом телевизор не берёт', () async {
    final tv = await home();
    final stranger = Cinema(
      PaperLink(),
      SavedMap(File('${temporaryFolder().path}/cinema.json')),
      hash: hash,
      keyOf: () => 'чужой',
    );
    final host = TvHost(tv.services.playback, cinema: tv.services.cinema);
    final film = await stranger.hide(ticket.toMap());
    expect(await host.obey({'do': 'film', 'hand': 'x', 'video': video('film-a'), 'at': 0, 'film': film}), isNull);
    expect(tv.services.playback.current, isNull);
  });
}
