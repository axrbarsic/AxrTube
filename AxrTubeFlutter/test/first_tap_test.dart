import 'package:axrtube/app/pages.dart';
import 'package:axrtube/axr/axr_settings.dart';
import 'package:axrtube/feed/video.dart';
import 'package:axrtube/feed/video_card.dart';
import 'package:axrtube/journal/journal_screen.dart';
import 'package:axrtube/rss/rss_screen.dart';
import 'package:axrtube/settings/sponsor_screen.dart';
import 'package:axrtube/settings/storage_screen.dart';
import 'package:axrtube/shorts/shorts_pager.dart';
import 'package:axrtube/transcript/transcript_screen.dart';
import 'package:axrtube/channel/channel_screen.dart';
import 'package:axrtube/channel/channels_screen.dart';
import 'package:axrtube/downloads/saved_screen.dart';
import 'package:axrtube/home/search_screen.dart';
import 'package:axrtube/settings/settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fonts.dart';

import 'bench.dart';

typedef Way = Future<void> Function(Bench bench);

final _phone = <String, Way>{
  'Главная': (_) async {},
  'AXR': (bench) async => bench.services.pages.select(AppTab.axr),
  'Подписки': (bench) async => bench.services.pages.select(AppTab.subscriptions),
  'Вы': (bench) async => bench.services.pages.select(AppTab.you),
  'Настройки': (bench) async => bench.services.pages.open(const SettingsScreen()),
  'Канал': (bench) async => bench.services.pages.open(const ChannelScreen(id: 'UC1', title: 'Канал')),
  'Каналы': (bench) async => bench.services.pages.open(const ChannelsScreen()),
  'Поиск': (bench) async => bench.services.pages.open(const SearchScreen()),
  'Сохранённое': (bench) async => bench.services.pages.open(const SavedScreen()),
  'Shorts': (bench) async {
    final videos = [
      for (var number = 1; number < 4; number++)
        Video(id: 'short00000$number', title: 'Коротко', channel: 'Канал', channelId: 'UC$number'),
    ];
    openShorts(bench.tester.element(find.byType(VideoCard).first), videos, videos.first);
    await bench.rest(6);
  },
  'Стенограмма': (bench) async {
    openTranscript(bench.tester.element(find.byType(VideoCard).first), const Video(id: 'video000001', title: 'Ролик'));
    await bench.rest(6);
  },
  'Настройки AXR': (bench) async => bench.services.pages.open(const AxrSettingsScreen()),
  'Хранилище': (bench) async => bench.services.pages.open(const StorageScreen()),
  'Спонсоры': (bench) async => bench.services.pages.open(const SponsorScreen()),
  'Журнал': (bench) async => bench.services.pages.open(const JournalScreen()),
  'Плеер': (bench) => bench.openVideo(),
  'Кнопки плеера': (bench) async {
    await bench.openVideo();
    await bench.tester.tapAt(const Offset(60, 160));
    await bench.rest();
  },
  'Комментарии': (bench) async {
    await bench.openVideo();
    await bench.tester.tap(find.textContaining('Комментарии').first);
    await bench.rest(6);
  },
  'Настройки плеера': (bench) async {
    await bench.openVideo();
    await bench.tester.tapAt(const Offset(60, 160));
    await bench.rest();
    await bench.tester.tap(find.bySemanticsLabel('Настройки').last);
    await bench.rest(6);
  },
};

final _mac = <String, Way>{
  'Главная': (_) async {},
  'Подписки': (bench) async => bench.services.pages.select(AppTab.subscriptions),
  'Фильмы': (bench) async => bench.services.pages.select(AppTab.films),
  'Вы': (bench) async => bench.services.pages.select(AppTab.you),
  'Канал': (bench) async => bench.services.pages.open(const ChannelScreen(id: 'UC1', title: 'Канал')),
  'Настройки': (bench) async => bench.services.pages.open(const SettingsScreen()),
  'RSS-ленты': (bench) async => bench.services.pages.open(const RssScreen()),
  'Поиск': (bench) async => bench.services.pages.open(const SearchScreen()),
  'Плеер': (bench) => bench.openVideo(),
};

/// Уже выбранная вкладка и недоступная кнопка молчат по праву.
bool _mayBeSilent(String screen, String name) =>
    name == screen ||
    const {'Все', 'Предыдущее видео', 'Картинка в картинке'}.contains(name) ||
    screen == 'Канал' && name == 'Видео';

/// Панель лежит поверх половины экрана, и под ней нажимать нечего.
bool _hasPanel(String screen) => screen == 'Комментарии' || screen == 'Настройки плеера';

/// Каждая кнопка каждого экрана нажимается один раз в только что открытом приложении.
/// Промолчала — значит, человеку пришлось бы нажимать снова.
void main() {
  setUpAll(loadFonts);

  void check(String mode, Bench Function(WidgetTester) bench, Map<String, Way> ways) {
    for (final MapEntry(key: screen, value: open) in ways.entries) {
      testWidgets('$mode, $screen: каждая кнопка отвечает с первого раза', (tester) async {
        final silent = <String>[], small = <String>{};
        for (var place = 0, total = 1; place < total; place++) {
          final one = bench(tester);
          await one.start();
          await open(one);
          await one.rest();
          final all = one.buttons();
          total = all.length;
          expect(total, greaterThan(place), reason: 'экран каждый раз один и тот же');
          if (place == 0) {
            for (final (:box, place: rect, :name) in all) {
              // Уехавшее под край и само видео под своими кнопками: целиться туда незачем.
              if (rect.height < box.size.height - 1 || name.isEmpty && rect.height > 200) continue;
              if (_hasPanel(screen) && !one.reaches(box, rect.center)) continue;
              // Под нижними вкладками: доедет прокруткой.
              if (rect.bottom > 900 && !one.reaches(box, rect.center)) continue;
              // Строка списка пересекла их край: тоже доедет. Сами вкладки целиком ниже этой черты.
              if (rect.top < 900 && rect.bottom > 900 && !one.reaches(box, rect.center + const Offset(0, 14))) continue;
              // Палец редко попадает в самую середину.
              const miss = 14.0;
              for (final shift in const [
                Offset(miss, 0),
                Offset(-miss, 0),
                Offset(0, miss),
                Offset(0, -miss),
                Offset.zero,
              ]) {
                if (!one.reaches(box, rect.center + shift)) small.add('«$name» ${rect.center} ${rect.size} $shift');
              }
            }
          }
          final it = all[place], before = one.deeds;
          await tester.tapAt(it.place.center);
          await one.rest(8);
          if (one.sense.silent.isNotEmpty && one.deeds == before && !_mayBeSilent(screen, it.name)) {
            silent.add('«${it.name}» ${it.place.center}');
          }
          expect(tester.takeException(), isNull, reason: it.name);
          await one.close();
        }
        expect(silent, isEmpty, reason: 'молчат');
        expect(small, isEmpty, reason: 'трудно попасть');
      });
    }
  }

  check('телефон', Bench.new, _phone);
  check('боевой', (tester) => Bench(tester, isCombat: true, isLight: true), _phone);
  check('Mac', (tester) => Bench(tester, isDesk: true), _mac);
}
