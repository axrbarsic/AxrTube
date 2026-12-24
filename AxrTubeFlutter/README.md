# AXR Tube на Flutter (проба для Android)

Отдельное приложение рядом с версией для iPhone на Swift; она остаётся основной.
Проба отвечает на три вопроса: играет ли звук при заблокированном экране, держит ли
эффект 120 кадров в секунду и сколько стоит полный перенос.

- `lib/core` — общие мелочи, `lib/youtube` — запросы и выбор источника, `lib/account` — вход по коду.
- `lib/player` — плеер для экранов, `lib/effects` — эффект под звук, `android/…/PlaybackService.kt` — служба с самим плеером.
- Проверка: `flutter analyze && flutter test`.
- Тесты кода под Android: `cd android && ./gradlew :app:testDebugUnitTest`.
- Файл для установки: `flutter build apk --release --target-platform android-arm64`.
- Живая проверка источника: `dart run tool/check_source.dart <id ролика>`.

Собирается и проходит тесты; на настоящем телефоне ещё не проверено.
