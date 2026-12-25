import 'dart:math';

import 'package:http/http.dart' as http;

import '../youtube/client_profile.dart';
import '../youtube/innertube.dart';
import '../journal/journal.dart';

/// Адреса отметок о просмотре, привязанные к аккаунту.
typedef ReportLinks = ({Uri start, Uri watched});

/// Отметки о просмотре: благодаря им ролик попадает в историю аккаунта с полоской прогресса.
class WatchReports {
  const WatchReports(this._http, this._tube);

  final http.Client _http;
  final InnerTube _tube;

  static const _letters = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz_-';

  /// Случайный код одного просмотра: по нему YouTube связывает отметки между собой.
  static String code() {
    final random = Random.secure();
    return [for (var index = 0; index < 16; index++) _letters[random.nextInt(_letters.length)]].join();
  }

  /// Адреса выдаёт только сайт и только вошедшему; `null` — отмечать некуда.
  Future<ReportLinks?> links(String videoId) async {
    try {
      final account = await _tube.token();
      if (account == null) return null;
      final answer = await _tube.playerAnswer(videoId, ClientProfile.safari, account: account);
      final places = answer['playbackTracking'];
      final start = places.at(['videostatsPlaybackUrl', 'baseUrl']).link;
      final watched = places.at(['videostatsWatchtimeUrl', 'baseUrl']).link;
      return (start: start ?? _spare('playback', videoId), watched: watched ?? _spare('watchtime', videoId));
    } on Exception catch (error) {
      const AppLog('Watchtime').notice('Адресов для истории нет: $error');
      return null;
    }
  }

  /// На случай, когда YouTube своего адреса не прислал. Без `c` отметка не засчитывается.
  static Uri _spare(String kind, String videoId) => Uri.https('www.youtube.com', '/api/stats/$kind', {
    'ns': 'yt',
    'el': 'detailpage',
    'docid': videoId,
    'c': ClientProfile.tv.name,
  });

  Future<void> started(ReportLinks links, String videoId, String code) =>
      _send(links.start, {'ver': '2', 'cpn': code, 'docid': videoId, 'cmt': '0'});

  Future<void> watched(ReportLinks links, String videoId, String code, {required Duration from, required Duration to}) {
    String seconds(Duration time) => (time.inMilliseconds / 1000).toStringAsFixed(3);
    return _send(links.watched, {
      'ver': '2',
      'cpn': code,
      'docid': videoId,
      'cmt': seconds(to),
      'st': seconds(from),
      'et': seconds(to),
    });
  }

  Future<void> _send(Uri address, Map<String, String> values) async {
    // Адрес приходит в ответе сервера, а с ним уходит ключ входа: чужим сайтам его не показываем.
    if (!address.isScheme('https') || !address.host.endsWith('.youtube.com')) return;
    // Значения, которые YouTube уже вписал в адрес, не трогаем: он их сверяет.
    final fresh = {...values}..removeWhere((name, _) => address.queryParameters.containsKey(name));
    final link = address.replace(query: [address.query, Uri(queryParameters: fresh).query].join('&'));
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final account = await _tube.token();
        if (account == null) return;
        await _http
            .get(link, headers: {'User-Agent': ClientProfile.safari.agent, 'Authorization': 'Bearer $account'})
            .timeout(InnerTube.patience);
        return;
      } on Exception catch (error) {
        const AppLog('Watchtime').notice('Отметка о просмотре не ушла: $error');
      }
    }
  }
}
