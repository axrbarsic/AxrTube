import 'dart:math';

import 'package:http/http.dart' as http;

import '../core/saved_map.dart';
import '../youtube/client_profile.dart';
import '../youtube/errors.dart';
import '../youtube/innertube.dart';
import '../youtube/player_info.dart';
import '../journal/journal.dart';

/// Адреса отметок о просмотре, привязанные к аккаунту.
typedef ReportLinks = ({Uri start, Uri watched});

/// Отметки о просмотре: благодаря им ролик попадает в историю аккаунта с полоской прогресса.
class WatchReports {
  WatchReports(this._http, this._tube, this._memory);

  final http.Client _http;
  final InnerTube _tube;

  final SavedMap _memory;

  /// Адреса даёт тот клиент, под которым вошли, то есть телевизор. На разных серверах он отвечает по-разному.
  static const _ways = [ClientProfile.tvSite, ClientProfile.tv];

  /// Отказали все: спрашивать при каждом ролике незачем, хватит раза в день.
  static const _restMs = 24 * 3600 * 1000;
  static const _refused = 'historyRefusedAt';
  bool get _isRefused => switch (_memory[_refused]) {
    final int at => DateTime.now().millisecondsSinceEpoch - at < _restMs,
    _ => false,
  };

  static const _letters = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz_-';

  /// Случайный код одного просмотра: по нему YouTube связывает отметки между собой.
  static String code() {
    final random = Random.secure();
    return [for (var index = 0; index < 16; index++) _letters[random.nextInt(_letters.length)]].join();
  }

  /// Адреса, привязанные к аккаунту; `null` — не дали, тогда годятся [spare].
  Future<ReportLinks?> links(String videoId) async {
    var refusals = 0;
    for (final client in _ways) {
      try {
        final account = await _tube.token();
        if (account == null || _isRefused) return null;
        final found = PlayerInfo.readReports(await _tube.playerAnswer(videoId, client, account: account));
        if (found.start != null && found.watched != null) return _filled(found, videoId);
        refusals++;
        _log.notice('Адресов для истории нет: ${Uri.parse(client.host).host} их не прислал');
      } on Exception catch (error) {
        if (error is HttpFailure && error.status ~/ 100 == 4 && error.status != 429) refusals++;
        _log.notice('Адресов для истории нет: ${Uri.parse(client.host).host}, $error');
      }
    }
    if (refusals == _ways.length) _memory[_refused] = DateTime.now().millisecondsSinceEpoch;
    return null;
  }

  static const _log = AppLog('Watchtime');

  /// Адреса из ответа плееру: чей это просмотр, YouTube узнаёт по ключу входа.
  static ReportLinks spare(String videoId, PlayerInfo? info) =>
      _filled(info?.reports ?? (start: null, watched: null), videoId);

  static ReportLinks _filled(({Uri? start, Uri? watched}) found, String videoId) =>
      (start: found.start ?? _spare('playback', videoId), watched: found.watched ?? _spare('watchtime', videoId));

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
        final answer = await _http
            .get(link, headers: {'User-Agent': ClientProfile.tvSite.agent, 'Authorization': 'Bearer $account'})
            .timeout(InnerTube.patience);
        _log.notice(
          '${address.pathSegments.last}: ответ ${answer.statusCode}, адрес ${address.queryParameters.containsKey('ei') ? 'выдан' : 'запасной'}',
        );
        return;
      } on Exception catch (error) {
        _log.notice('Отметка о просмотре не ушла: $error');
      }
    }
  }
}
