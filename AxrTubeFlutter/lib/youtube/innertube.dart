import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../cinema/cinema_file.dart';
import '../core/json.dart';
import 'client_profile.dart';
import 'errors.dart';
import 'player_info.dart';

/// Обращения к YouTube от имени одного зрителя.
class InnerTube {
  InnerTube(this._http, {this.token = _noAccount, this._networkName = _unknownNetwork, this._isApart = false});

  /// Разбирать большие ответы в стороне от экрана: лента приходит как раз посреди прокрутки.
  final bool _isApart;
  static const _big = 40 << 10;

  Future<Json> _read(Uint8List bytes) async =>
      Json(_isApart && bytes.length > _big ? await _readApart(bytes) : _decode(bytes));

  static Future<Object?> _readApart(Uint8List bytes) => Isolate.run(() => _decode(bytes));
  static Object? _decode(Uint8List bytes) => jsonDecode(utf8.decode(bytes));

  final Future<String> Function() _networkName;

  static const patience = Duration(seconds: 30);

  final http.Client _http;

  /// Действующий ключ входа или `null`, если человек не вошёл.
  final Future<String?> Function() token;

  static Future<String?> _noAccount() async => null;

  /// Под этим кодом YouTube запоминает устройство. Без него часть клиентов отказывает.
  String? _visitor;
  ({int value, DateTime at})? _timestamp;

  /// Плеер и стенограмма спрашивают об одном ролике почти сразу: им хватает одного ответа.
  static const _shared = Duration(seconds: 5);
  final _asked = <(String, String), ({Future<PlayerInfo> answer, DateTime at})>{};

  Future<PlayerInfo> player(String videoId, ClientProfile client) {
    final now = DateTime.now(), key = (videoId, client.name);
    _asked.removeWhere((_, one) => now.difference(one.at) > _shared);
    if (_asked[key] case final recent?) return recent.answer;
    final answer = _player(videoId, client);
    _asked[key] = (answer: answer, at: now);
    // Отказ не запоминаем: повтор должен спросить заново.
    unawaited(answer.then((_) {}, onError: (_) => _asked.remove(key)));
    return answer;
  }

  /// Сеть, в которой получен код посетителя: имена её интерфейсов.
  String? _network;

  static Future<String> _unknownNetwork() async => '';

  /// Включили VPN или перешли с Wi-Fi на сотовую: старый код посетителя приведёт к отказам.
  Future<void> _noticeNetwork() async {
    try {
      final now = await _networkName();
      if (now.isEmpty) return;
      if (_network != null && _network != now) forgetVisitor();
      _network = now;
    } on Exception {
      // система не говорит: останется прежний код
    }
  }

  Future<PlayerInfo> _player(String videoId, ClientProfile client) async {
    await _noticeNetwork();
    final wasKnown = _visitor != null;
    try {
      return PlayerInfo.read(await playerAnswer(videoId, client), videoId);
    } on Suspected {
      // Под подозрением сам код посетителя: с ним откажут и дальше. Новый просим один раз.
      forgetVisitor();
      if (!wasKnown || !client.secondTry) rethrow;
      return PlayerInfo.read(await playerAnswer(videoId, client), videoId);
    }
  }

  /// Ответ о ролике целиком; с [account] он привязан к аккаунту.
  Future<Json> playerAnswer(String videoId, ClientProfile client, {String? account}) async {
    if (isCinema(videoId)) throw const Unavailable('Это файл с телефона, а не ролик YouTube');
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
      final json = await _read(answer.bodyBytes);
      _visitor ??= json.at(['responseContext', 'visitorData']).string;
      return json;
    } on FormatException {
      throw const BadAnswer();
    }
  }

  /// Боковая панель сайта: отвечает без входа, без ключа и без кода посетителя. [language] — язык интерфейса.
  Future<Json> panel(Map<String, Object?> body, {required String language, required String fields}) async {
    const client = ClientProfile.safari;
    final answer = await _http
        .post(
          Uri.parse('${client.host}get_panel').replace(queryParameters: {'prettyPrint': 'false', r'$fields': fields}),
          headers: {
            'Content-Type': 'application/json',
            'Origin': 'https://www.youtube.com',
            'User-Agent': client.agent,
            'X-YouTube-Client-Name': client.id,
            'X-YouTube-Client-Version': client.version,
          },
          body: jsonEncode({
            ...body,
            'context': {
              'client': {'clientName': client.name, 'clientVersion': client.version, 'hl': language},
            },
          }),
        )
        .timeout(patience);
    if (answer.statusCode ~/ 100 != 2) throw HttpFailure(answer.statusCode);
    try {
      return await _read(answer.bodyBytes);
    } on FormatException {
      throw const BadAnswer();
    }
  }

  /// Обычная страница; [minds] — сообщить ошибкой, если YouTube просит не частить.
  Future<String?> page(Uri url, {bool minds = false}) async {
    final answer = await _http.get(url).timeout(patience);
    if (minds && answer.statusCode == 429) throw const HttpFailure(429);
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
