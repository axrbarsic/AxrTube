import 'package:axrtube/channel/channel_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'bench.dart';
import 'fonts.dart';

bool _isFollow(String name) => name == 'Подписка' || name == 'Подписаться' || name.startsWith('Вы подписаны');

/// Одно касание — одно решение: оно сразу видно и один раз уходит на YouTube.
void main() {
  setUpAll(loadFonts);

  final benches = <String, Bench Function(WidgetTester)>{
    'телефон': Bench.new,
    'боевой режим': (tester) => Bench(tester, isCombat: true, isLight: true),
    'Mac': (tester) => Bench(tester, isDesk: true),
  };

  for (final MapEntry(key: mode, value: make) in benches.entries) {
    Future<List<String>> press(WidgetTester tester, Future<void> Function(Bench) open, String words) async {
      final bench = make(tester);
      await bench.start();
      await open(bench);
      await bench.rest();
      final button = bench.buttons().where((one) => one.name.split(' ').first == words.split(' ').first);
      final it = button.firstWhere((one) => one.name.startsWith(words), orElse: () => fail('нет кнопки «$words»'));
      await tester.tapAt(it.place.center);
      await bench.rest(8);
      final sent = [...bench.sent];
      await bench.close();
      return sent;
    }

    testWidgets('$mode: «Нравится» и «Не нравится» с одного касания', (tester) async {
      expect(await press(tester, (bench) => bench.openVideo(), 'Нравится'), ['like/like']);
      expect(await press(tester, (bench) => bench.openVideo(), 'Не нравится'), ['like/dislike']);
    });

    testWidgets('$mode: подписка с одного касания в плеере и на канале', (tester) async {
      Future<void> channel(Bench bench) async => bench.services.pages.open(const ChannelScreen(id: 'UC1', title: 'К'));
      for (final open in [(Bench bench) => bench.openVideo(), channel]) {
        final bench = make(tester);
        await bench.start();
        await open(bench);
        await bench.rest();
        final it = bench.buttons().firstWhere((one) => _isFollow(one.name));
        final wasOn = it.name.startsWith('Вы подписаны');
        await tester.tapAt(it.place.center);
        await bench.rest(8);
        // Отписка сперва переспрашивает.
        if (wasOn && bench.sent.isEmpty) {
          await tester.tap(find.text('Отписаться').last);
          await bench.rest(8);
        }
        expect(bench.sent, [wasOn ? 'subscription/unsubscribe' : 'subscription/subscribe']);
        final now = bench.buttons().firstWhere((one) => _isFollow(one.name));
        expect(now.name.startsWith('Вы подписаны'), !wasOn, reason: 'кнопка показывает новое решение');
        await bench.close();
      }
    });
  }
}
