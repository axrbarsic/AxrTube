/// Под каким из приложений YouTube мы обращаемся к серверу. От этого зависит,
/// какие потоки он отдаст. Значения те же, что в версии для iPhone.
class ClientProfile {
  const ClientProfile({
    required this.name,
    required this.id,
    required this.version,
    required this.agent,
    this.host = site,
    this.key = _publicKey,
    this.html5 = false,
    this.timestamp = false,
    this.visitor = false,
    this.secondTry = false,
    this.fields = const {},
  });

  static const site = 'https://www.youtube.com/youtubei/v1/';
  static const api = 'https://youtubei.googleapis.com/youtubei/v1/';

  final String name;

  /// Номер клиента для заголовка `X-YouTube-Client-Name`.
  final String id;
  final String version;
  final String agent;
  final String host;
  final String key;

  /// Чего клиент ждёт в запросе; без нужного поля YouTube отвечает отказом.
  final bool html5, timestamp, visitor;

  /// Первый ответ только выдаёт код посетителя, потоки приходят на повторный запрос.
  final bool secondTry;
  final Map<String, Object> fields;

  /// Поле `context` запроса.
  Map<String, Object> context(String? visitorData) => {
    'client': {
      'hl': 'en',
      'gl': 'US',
      ...fields,
      'clientName': name,
      'clientVersion': version,
      if (visitor && visitorData != null) 'visitorData': visitorData,
    },
  };

  // Оба ключа открытые: первый лежит в коде страницы youtube.com, второй в yt-dlp.
  static const _publicKey = 'AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8'; // gitleaks:allow
  static const _deviceKey = 'AIzaSyDCU8mBbAkSfXX4txZFpEpPEBoAOUMCxkU'; // gitleaks:allow

  static const _visionAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 '
      '(KHTML, like Gecko) Version/26.0 Safari/605.1.15';
  static const _questAgent =
      'com.google.android.apps.youtube.vr.oculus/1.65.10 '
      '(Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip';

  static const _safari =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 '
      '(KHTML, like Gecko) Version/15.5 Safari/605.1.15,gzip(gfe)';

  static const _chrome =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

  /// Сайт: лента без входа и поиск.
  static const web = ClientProfile(name: 'WEB', id: '1', version: '2.20260206.01.00', agent: _chrome, visitor: true);

  /// То же с русскими подписями; сами ролики по языку не отбираются.
  static const search = ClientProfile(
    name: 'WEB',
    id: '1',
    version: '2.20260206.01.00',
    agent: _chrome,
    fields: {'hl': 'ru', 'gl': 'RU'},
  );

  /// Тот же телевизор, но через сайт: вход по коду он принимает, а адреса отметок о просмотре отдаёт вместе с роликом.
  static const tvSite = ClientProfile(
    name: 'TVHTML5',
    id: '7',
    version: '7.20260311.12.00',
    agent: _chrome,
    html5: true,
    timestamp: true,
    visitor: true,
  );

  /// Сайт в Safari: под ним спрашиваем подписи адресов.
  static const safari = ClientProfile(
    name: 'WEB',
    id: '1',
    version: '2.20260114.08.00',
    agent: _safari,
    html5: true,
    timestamp: true,
    visitor: true,
    fields: {'hl': 'en', 'timeZone': 'UTC', 'utcOffsetMinutes': 0, 'userAgent': _safari},
  );

  /// Телевизор. К нему привязан вход по коду, поэтому через него идёт всё личное.
  static const tv = ClientProfile(
    name: 'TVHTML5',
    id: '7',
    version: '7.20260311.12.00',
    agent: _chrome,
    host: api,
    visitor: true,
  );

  /// То же с русскими названиями, как у остальной страницы ролика.
  static const tvRussian = ClientProfile(
    name: 'TVHTML5',
    id: '7',
    version: '7.20260311.12.00',
    agent: _chrome,
    host: api,
    visitor: true,
    fields: {'hl': 'ru'},
  );

  /// Vision Pro: первый источник, отдаёт HLS.
  static const vision = ClientProfile(
    name: 'VISIONOS',
    id: '101',
    version: '1.02',
    agent: _visionAgent,
    key: _deviceKey,
    html5: true,
    visitor: true,
    secondTry: true,
    fields: {
      'deviceMake': 'Apple',
      'deviceModel': 'RealityDevice17,1',
      'userAgent': _visionAgent,
      'osName': 'visionOS',
      'osVersion': '26.5.23O471',
    },
  );

  /// Шлем Quest: отдельные файлы звука и картинки.
  static const quest = ClientProfile(
    name: 'ANDROID_VR',
    id: '28',
    version: '1.65.10',
    agent: _questAgent,
    key: _deviceKey,
    html5: true,
    timestamp: true,
    visitor: true,
    fields: {
      'deviceMake': 'Oculus',
      'deviceModel': 'Quest 3',
      'androidSdkVersion': 32,
      'userAgent': _questAgent,
      'osName': 'Android',
      'osVersion': '12L',
    },
  );

  /// iPhone: звук и картинка отдельными файлами. Проверено 26.12.2026: адреса открытые.
  static const iOS = ClientProfile(
    name: 'iOS',
    id: '5',
    version: '21.02.3',
    agent: 'com.google.ios.youtube/21.02.3 (iPhone16,2; U; CPU iOS 27_2 like Mac OS X;)',
    host: api,
    fields: {
      'clientScreen': 'WATCH',
      'deviceMake': 'Apple',
      'deviceModel': 'iPhone16,2',
      'osName': 'iPhone',
      'osVersion': '27.2',
    },
  );

  /// Мобильный сайт на iPad: один файл со звуком и картинкой.
  static const mobileWeb = ClientProfile(
    name: 'MWEB',
    id: '2',
    version: '2.20260115.01.00',
    agent:
        'Mozilla/5.0 (iPad; CPU OS 16_7_10 like Mac OS X) AppleWebKit/605.1.15 '
        '(KHTML, like Gecko) Version/16.6 Mobile/15E148 Safari/604.1,gzip(gfe)',
    html5: true,
    timestamp: true,
    visitor: true,
    fields: {'clientScreen': 'WATCH'},
  );

  static const android = ClientProfile(
    name: 'ANDROID',
    id: '3',
    version: '21.26.364',
    agent: 'com.google.android.youtube/21.26.364 (Linux; U; Android 11) gzip',
    host: api,
    fields: {'androidSdkVersion': 30, 'osName': 'Android', 'osVersion': '11'},
  );
}
