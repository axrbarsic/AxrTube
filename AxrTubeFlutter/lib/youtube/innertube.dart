import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/json.dart';
import 'client_profile.dart';
import 'errors.dart';
import 'player_info.dart';

/// Обращения к YouTube от имени одного зрителя.
class InnerTube {
  InnerTube(this._http, {this.token = _noAccount});

  static const patience = Duration(seconds: 30);

  final http.Client _http;

  /// Действующий ключ входа или `null`, если человек не вошёл.
  final Future<String?> Function() token;

  static Future<String?> _noAccount() async => null;

  /// Под этим кодом YouTube запоминает устройство. Без него часть клиентов отказывает.
  String? _visitor;
  ({int value, DateTime at})? _timestamp;

  Future<PlayerInfo> player(String videoId, ClientProfile client) async =>
      PlayerInfo.read(await playerAnswer(videoId, client), videoId);

  /// Ответ о ролике целиком; с [account] он привязан к аккаунту.
  Future<Json> playerAnswer(String videoId, ClientProfile client, {String? account}) async {
    final stranger = _visitor == null;
    final timestamp = client.timestamp ? await _signatureTimestamp() : null;
    final playback = {if (client.html5) 'html5Preference': 'HTML5_PREF_WANTS', 'signatureTimestamp': ?timestamp};
    final body = {
      'videoId': videoId,
      'racyCheckOk': true,
      'contentCheckOk': true,
      if (playback.isNotEmpty) 'playbackContext': {'contentPlaybackContext': playback},
    };
    var answer = await send('player', client, body, account: account);
    if (stranger && client.secondTry && _visitor != null) {
      answer = await send('player', client, body, account: account);
    }
    return answer;
  }

  /// Код посетителя привязан к адресу сети: после её смены старый приводит к отказам.
  void forgetVisitor() => _visitor = null;

  /// Один запрос. `account` — ключ входа; открытый ключ приложения вместе с ним не отправляется.
  Future<Json> send(
    String endpoint,
    ClientProfile client,
    Map<String, Object?> body, {
    String? account,
    String? fields,
  }) async {
    final visitor = client.visitor ? _visitor : null;
    final answer = await _http
        .post(
          Uri.parse('${client.host}$endpoint').replace(
            queryParameters: {if (account == null) 'key': client.key, 'prettyPrint': 'false', 'fields': ?fields},
          ),
          headers: {
            'Content-Type': 'application/json',
            'User-Agent': client.agent,
            'X-YouTube-Client-Name': client.id,
            'X-YouTube-Client-Version': client.version,
            if (client.host == ClientProfile.site) 'Origin': 'https://www.youtube.com',
            'X-Goog-Visitor-Id': ?visitor,
            if (account != null) 'Authorization': 'Bearer $account',
            if (account != null && client.host == ClientProfile.site) 'X-Goog-AuthUser': '0',
          },
          body: jsonEncode({...body, 'context': client.context(_visitor)}),
        )
        .timeout(patience);
    if (answer.statusCode ~/ 100 != 2) throw HttpFailure(answer.statusCode);
    try {
      final json = Json(jsonDecode(utf8.decode(answer.bodyBytes)));
      _visitor ??= json.at(['responseContext', 'visitorData']).string;
      return json;
    } on FormatException {
      throw const BadAnswer();
    }
  }

  /// Обычная страница.
  Future<String?> page(Uri url) async {
    final answer = await _http.get(url).timeout(patience);
    return answer.statusCode ~/ 100 == 2 ? utf8.decode(answer.bodyBytes, allowMalformed: true) : null;
  }

  /// Версия плеера сайта. Без неё часть клиентов отвечает «обновите страницу».
  Future<int?> _signatureTimestamp() async {
    final known = _timestamp;
    if (known != null && DateTime.now().difference(known.at) < const Duration(hours: 1)) return known.value;
    try {
      final page = await _http.get(Uri.parse('https://www.youtube.com/')).timeout(patience);
      final found = RegExp(r'"STS"\s*:\s*(\d+)').firstMatch(page.body)?.group(1);
      if (found == null) return null;
      final value = int.parse(found);
      _timestamp = (value: value, at: DateTime.now());
      return value;
    } on Exception {
      return null; // запрос уйдёт без неё
    }
  }
}
