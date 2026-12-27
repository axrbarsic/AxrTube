import 'dart:io';

import 'package:http/http.dart' as http;

import '../youtube/errors.dart';

/// Дорожка потока HLS: список её кусков.
class HlsTrack {
  const HlsTrack({required this.list, required this.codec, this.width = 0, this.height = 0, this.bandwidth = 0});

  final Uri list;
  final String codec;
  final int width, height, bandwidth;

  bool get isPicture => width > 0;
  int get side => width < height ? width : height;

  /// Номер дорожки у YouTube и язык: по ним начатый файл узнаёт своё продолжение.
  String get name {
    final path = list.pathSegments;
    String after(String word) {
      final at = path.indexOf(word);
      return at < 0 || at + 1 >= path.length ? '' : path[at + 1];
    }

    final voice = after('xtags').replaceAll(RegExp('[^A-Za-z0-9]'), '');
    return '${after('itag')}$voice';
  }
}

/// Общий список потока: какие в нём голоса и качества.
class HlsMaster {
  const HlsMaster._(this._sounds, this.pictures);

  final List<({String group, String label, String language, HlsTrack track})> _sounds;
  final List<HlsTrack> pictures;

  static HlsMaster read(String text, Uri base) {
    final lines = text.split('\n').map((line) => line.trim()).where((line) => line.isNotEmpty).toList();
    final pictures = <HlsTrack>[], codecs = <String, String>{}, weights = <String, int>{};
    for (var index = 0; index + 1 < lines.length; index++) {
      if (!lines[index].startsWith('#EXT-X-STREAM-INF:')) continue;
      final about = _fields(lines[index]), size = (about['RESOLUTION'] ?? '').split('x').map(int.tryParse).toList();
      final parts = (about['CODECS'] ?? '').split(','), group = about['AUDIO'] ?? '';
      codecs[group] = parts.last;
      weights[group] = switch (parts.last) {
        'mp4a.40.5' => 50000,
        _ => 130000,
      };
      if (size case [final int width, final int height]) {
        pictures.add(
          HlsTrack(
            list: base.resolve(lines[index + 1]),
            codec: parts.first,
            width: width,
            height: height,
            bandwidth: int.tryParse(about['BANDWIDTH'] ?? '') ?? 0,
          ),
        );
      }
    }
    final sounds = [
      for (final line in lines)
        if (line.startsWith('#EXT-X-MEDIA:'))
          if (_fields(line) case {'TYPE': 'AUDIO', 'URI': final uri, 'GROUP-ID': final group})
            (
              group: group,
              label: (_fields(line)['NAME'] ?? '').toLowerCase(),
              language: _fields(line)['LANGUAGE'] ?? '',
              track: HlsTrack(
                list: base.resolve(uri),
                codec: codecs[group] ?? 'mp4a.40.2',
                bandwidth: weights[group] ?? 130000,
              ),
            ),
    ];
    return HlsMaster._(sounds, pictures);
  }

  /// Русский голос, а если его нет, то оригинал, а не дубляж. Плеер телефона понимает только AAC.
  HlsTrack? sound({required bool lightest}) {
    final known = _sounds.where((one) => one.track.codec.startsWith('mp4a')).toList();
    final russian = known
        .where((one) => one.language.startsWith('ru') || one.label.startsWith(RegExp('рус|russian')))
        .toList();
    final original = known.where((one) => one.label.contains('original')).toList();
    final own = known.where((one) => !one.label.contains('dubbed')).toList();
    final pool = russian.isNotEmpty
        ? russian
        : original.isNotEmpty
        ? original
        : own.isNotEmpty
        ? own
        : known;
    if (pool.isEmpty) return null;
    pool.sort((a, b) => a.track.bandwidth - b.track.bandwidth);
    // При равном весе порядок списка сохраняем: первым YouTube ставит главный голос.
    final weight = (lightest ? pool.first : pool.last).track.bandwidth;
    return known.firstWhere((one) => pool.contains(one) && one.track.bandwidth == weight).track;
  }

  /// Картинка не крупнее [side]: её играет любой телефон.
  HlsTrack? picture({required int side}) {
    final films = pictures.where((film) => film.codec.startsWith('avc1')).toList()
      ..sort((a, b) => a.side == b.side ? a.bandwidth - b.bandwidth : a.side - b.side);
    return films.where((film) => film.side <= side).lastOrNull ?? films.firstOrNull;
  }

  static List<Uri> pieces(String text, Uri base) => [
    for (final line in text.split('\n').map((line) => line.trim()))
      if (line.isNotEmpty && !line.startsWith('#')) base.resolve(line),
  ];

  static Map<String, String> _fields(String line) => {
    for (final found in RegExp('([A-Z0-9-]+)=("[^"]*"|[^,]*)').allMatches(line.substring(line.indexOf(':') + 1)))
      found[1]!: found[2]!.replaceAll('"', ''),
  };
}

/// Ответ сервера с проверкой кода.
Future<http.Response> fetchHls(http.Client web, Uri link, String agent) async {
  final answer = await web.get(link, headers: {'User-Agent': agent}).timeout(const Duration(seconds: 40));
  // Просьба не частить: дело не в куске, притормозить должны все закачки.
  if (answer.statusCode == 429) throw HttpFailure(answer.statusCode);
  if (answer.statusCode != 200 || answer.bodyBytes.isEmpty) {
    throw HttpException('Сервер не отдал кусок (${answer.statusCode})');
  }
  return answer;
}
