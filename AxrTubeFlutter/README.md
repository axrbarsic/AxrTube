# AXR Tube на Flutter (проба для Android и iPhone)

Отдельное приложение рядом с версией для iPhone на Swift; она остаётся основной.
Проба отвечает на три вопроса: играет ли звук при заблокированном экране, держит ли
эффект 120 кадров в секунду и сколько стоит полный перенос.

Экраны и поведение переносятся с iPhone один в один. Сначала основа: ленты, карточки, поиск, каналы,
плеер, Боевой режим, закачки, настройки. Украшения — последними. Что уже совпадает и чего ещё нет,
записано в [PARITY.md](PARITY.md).

- `lib/app` — из чего собрано приложение, `lib/look` — общий вид, `lib/home`, `lib/settings`, `lib/shorts`, `lib/rss` — экраны.
- `lib/youtube` — запросы и выбор источника, `lib/feed` — ленты и карточки, `lib/account` — вход по коду.
- `lib/player` — очередь и экран плеера, `lib/watch` — всё под видео, `lib/channel` — каналы и подписки,
  `android/…/PlaybackService.kt` — служба с самим плеером.
- `lib/downloads` — закачка, `lib/transcript` — стенограмма, `lib/effects` — эффекты под звук. Рисует их видеочип: код в `android/…/effects`
  (стенограммы — в `effects/words`),
  рисунок в `android/app/src/main/assets/effects`. Посмотреть рисунок без телефона: `tool/effects/index.html`
  через любой локальный веб-сервер, запущенный в этой папке.
- `lib/sense` — самоконтроль: обещания плеера, осмотр экрана, молчащие кнопки, собственные нормы времени.
- `ios/Runner` — связь экранов с iPhone. Плеер, кэш, осциллографы и стенограммы там те же, что в приложении на Swift:
  их отдаёт пакет `../AxrTube`, папка `Embedding`.
- `lib/torrents` — раздел «Фильмы» и торренты, общие для iPhone, Android и Mac. На Android качает
  [libtorrent4j](https://github.com/aldenml/libtorrent4j) (MIT), код в `android/…/torrent`.
- `lib/web` — встроенный браузер, на iPhone он в пакете `ios/WebStage` (WebKit, `swift test`
  проверяет его на живых страницах), на Android в `android/…/web`: системный WebView в цветах приложения.
- `lib/mac`, `macos/Runner` — приложение для Mac: окно, клавиши и отправка фильма на телевизор. YouTube играет плеер из
  пакета `../AxrTube`, фильмы — [VLCKit](https://code.videolan.org/videolan/VLCKit) (LGPL-2.1) в пакете `macos/FilmStage`,
  торренты качает [rqbit](https://github.com/ikatson/rqbit) (Apache-2.0). `apple` — код, общий для iPhone и Mac.
  Собирает и ставит `../Tools/mac_build.sh install`.
- `native/shield` — блокировка рекламы в браузере: движок [adblock-rust](https://github.com/brave/adblock-rust) из Brave
  (MPL-2.0), списки и заплатки из [adblock-resources](https://github.com/brave/adblock-resources) приложение берёт само.
  Папка `shield` — заплатки [uBlock Origin](https://github.com/gorhill/uBlock) (GPL-3.0), собирает `../Tools/shield_pack.mjs`.
  Собирает `Tools/shield_engine.sh`; перед сборкой Android его надо запустить один раз.
- `lib/iphone`, `ios/FilmStage`, `ios/TorrentEngine` — фильмы и торренты на iPhone: тот же rqbit, собранный библиотекой, и
  MobileVLCKit (LGPL-2.1). Перед первой сборкой для iPhone оба готовит `../Tools/ios_engines.sh`, нужен Rust.
  Просмотр без закачки добавляет в rqbit правка `ios/TorrentEngine/rqbit.patch`: её применяет тот же скрипт.
- `lib/dub`, `ios/VoiceStage` — русский голос поверх ролика: [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) (Apache-2.0).
  Телевизору готовый голос отправляет `voice_post.dart`, принимает `lib/tv/tv_voice.dart`.
  Перед первой сборкой его приносит `../Tools/voice_engine.sh`, для iPhone — `../Tools/voice_engine.sh iphone`.
- `lib/speech` — страница «Голос и перевод»: все настройки речи и все нейросети в одном месте.
- `lib/stress`, `voice` — ударения для русского голоса: словарь и модель из [RUAccent](https://huggingface.co/ruaccent/accentuator) (MIT),
  собирает `../Tools/stress_pack.py`.
- `lib/tale`, `ios/VoiceStage/Sources/TaleFilm` — «Текст в видео»: чтение вслух, музыка и сборка видео.
- `native/interpreter` — перевод на телефоне без сети: [TinyTranslate](https://github.com/dkaraush/tinytranslate) (Apache-2.0),
  и распознавание речи: [TinyASR](https://github.com/dkaraush/tinyasr) (Apache-2.0),
  собирает тот же `../Tools/voice_engine.sh`.
- `lib/talk`, `lib/crowd`, `native/voices` — «Переводчик» и кто говорит: blood-stt (Apache-2.0) и модель
  [NVIDIA Nemotron 3 Diarization](https://huggingface.co/nvidia/Nemotron-3-Diarization) (OpenMDW-1.1), её приложение качает само.
  Перед первой сборкой Android нужен `../Tools/crowd_engine.sh`. Для iPhone его зовёт сам `voice_engine.sh iphone`.
- `lib/sight`, `AxrTube/Sources/AxrTube/Views/Room` — «Матрица» через камеру: нейросеть глубины Depth Anything 3 Small (Apache-2.0) и рисование знаками.
- Версии готовых движков записаны в `../Tools/engines.json`, вместе с контрольными суммами. Не вышло ли новое, скажет
  `python3 ../Tools/check_engines.py`; сам он ничего не меняет.
- Звук DTS и TrueHD на Android разбирает декодер FFmpeg из [Jellyfin](https://github.com/jellyfin/jellyfin-androidx-media) (GPL-3.0).
- Проверка: `flutter analyze && flutter test`.
- Каждая кнопка почти всех экранов нажимается один раз в свежем приложении и обязана ответить: `test/first_tap_test.dart`.
- «Обезьянка» нажимает наугад и портит сеть: `AXR_CHAOS=<первый номер>:<сколько> flutter test test/monkey_test.dart`.
  Сбой повторяется по номеру.
- Сравнение с версией на Swift: `python3 ../Tools/check_parity.py` — по составу, `../Tools/pull_journal.sh` — по журналам
- Сплошная сверка с кодом на Swift: `python3 ../Tools/audit/audit.py` — у каждого файла записано, есть ли то же самое на iPhone и на Android
- Сверка экранов со Swift на Mac: `../Tools/twin/compare.sh` — обе версии проходят одни шаги с одними ответами YouTube, а отчёт с
  картинками называет разницу в словах, шрифтах, цветах, отступах и кнопках. Другой размер экрана расхождением не считается
  обеих версий с одного телефона.
- Тесты кода под Android: `cd android && ./gradlew :app:testDebugUnitTest`.
- Живая проверка торрентов Android на компьютере: те же тесты с `TORRENT_LIB=<libtorrent4j.dylib> TORRENT=<ссылка magnet>`.
- Файл для установки: `flutter build apk --release --target-platform android-arm64`. Выложить его, чтобы сработала кнопка
  «Обновить»: `../Tools/publish_android.sh <файл.apk> "Что нового"`.
- Сборка для iPhone (iOS 26 или новее): `flutter build ios --release`. Команда и имя приложения берутся из
  `../AxrTubeApp/Config/Secrets.xcconfig`, для этой версии к имени добавляется `.flutter`; другое имя можно задать
  в `ios/Flutter/Local.xcconfig`. Приложение встаёт рядом с версией на Swift и её данных не видит.
- Живая проверка лент и субтитров: `dart run tool/check_feeds.dart <запрос>`.
- Вид экранов без телефона: `SCREEN_SHOTS=папка FLUTTER_ROOT=… flutter test test/screens_test.dart`.
- Живая проверка стенограммы: `dart run tool/check_transcript.dart <id ролика>`.
- Мешает ли закачка экрану: `dart run tool/check_lag.dart`, для сравнения с ключом `--here`.
- Живой замер скорости закачки: `dart run tool/check_speed.dart <id ролика>`.
- Живая проверка источника: `dart run tool/check_source.dart <id ролика>`.
- Живая проверка торрентов на Mac: `RQBIT=<путь к rqbit> TORRENT=<ссылка magnet> flutter test tool/check_torrents.dart`.

Готовый файл для Android: [AxrTube.apk](https://github.com/axrbarsic/AxrTube/releases/latest/download/AxrTube.apk).

Собирается и проходит тесты. На телефоне с Android проверены только установка и запуск. Версия для iPhone стоит
на iPhone 17 Pro Max: звук, осциллограф и ленты там работают, остальное проверяется.
