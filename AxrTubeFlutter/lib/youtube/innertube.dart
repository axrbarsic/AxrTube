import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/json.dart';
import 'client_profile.dart';
import 'errors.dart';
import 'player_info.dart';

/// Обращения к YouTube от имени одного зрителя.
class InnerTube {
  InnerTube(this._http);

  static const patience = Duration(seconds: 30);

  final http.Client _http;

  /// Под этим кодом YouTube запоминает устройство. Без него часть клиентов отказывает.
  String? _visitor;
  ({int value, DateTime at})? _timestamp;

  Future<PlayerInfo> player(String videoId, ClientProfile client) async {
    final stranger = _visitor == null;
    final timestamp = client.timestamp ? await _signatureTimestamp() : null;
    final playback = {if (client.html5) 'html5Preference': 'HTML5_PREF_WANTS', 'signatureTimestamp': ?timestamp};
    final body = {
      'videoId': videoId,
      'racyCheckOk': true,
      'contentCheckOk': true,
      if (playback.isNotEmpty) 'playbackContext': {'contentPlaybackContext': playback},
    };
    var answer = await _send('player', client, body);
    if (_visitor == null) {
      _visitor = answer.at(['responseContext', 'visitorData']).string;
      if (stranger && client.secondTry && _visitor != null) answer = await _send('player', client, body);
    }
    return PlayerInfo.read(answer, videoId);
  }

  /// Код посетителя привязан к адресу сети: после её смены старый приводит к отказам.
  void forgetVisitor() => _visitor = null;

  Future<Json> _send(String endpoint, ClientProfile client, Map<String, Object?> body) async {
    final visitor = client.visitor ? _visitor : null;
    final answer = await _http
        .post(
          Uri.parse('${client.host}$endpoint').replace(queryParameters: {'key': client.key, 'prettyPrint': 'false'}),
          headers: {
            'Content-Type': 'application/json',
            'User-Agent': client.agent,
            'X-YouTube-Client-Name': client.id,
            'X-YouTube-Client-Version': client.version,
            if (client.host == ClientProfile.site) 'Origin': 'https://www.youtube.com',
            'X-Goog-Visitor-Id': ?visitor,
          },
          body: jsonEncode({...body, 'context': client.context(_visitor)}),
        )
        .timeout(patience);
    if (answer.statusCode ~/ 100 != 2) throw HttpFailure(answer.statusCode);
    try {
      return Json(jsonDecode(utf8.decode(answer.bodyBytes)));
    } on FormatException {
      throw const BadAnswer();
    }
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
