import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';
import 'neighbours_test.dart' show until;
import 'tv_test.dart' show Room;

/// Два телефона и один телевизор: пульт у кого-то одного.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Room tv, first, second;

  Future<void> give(Room phone, {bool picksUp = false}) async {
    phone.services.tv.isOn
        ? await phone.services.tv.disconnect()
        : await phone.services.tv.connect(tv.services.tvHost.obey, picksUp: picksUp);
  }

  setUp(() async {
    (tv, first, second) = (Room(isTv: true), Room(), Room());
    await first.services.playback.open(video('a'), from: [video('a'), video('b'), video('c')]);
    await give(first);
    await first.services.playback.retry();
    await until(() => !tv.services.playback.isOpening && tv.services.playback.current?.id == 'a');
    tv.say('a', 100);
  });
  tearDown(() {
    for (final phone in [first, second]) {
      phone.services.tv.dispose();
    }
  });

  test('у телефонов разные имена, и они переживают перезапуск', () {
    expect(first.services.tv.hand, isNotEmpty);
    expect(first.services.tv.hand, isNot(second.services.tv.hand));
    expect(first.services.memory['hand'], first.services.tv.hand);
  });

  test('второй подхватывает ролик с очередью, первый отпускает и ничего не останавливает', () async {
    final opened = tv.player.opened.length;
    await give(second, picksUp: true);
    final hand = second.services.playback;
    await until(() => hand.current?.id == 'a' && !hand.isOpening);
    expect((hand.queue.next?.id, hand.state.value.position.inSeconds >= 100), ('b', true));
    await until(() => !first.services.tv.isOn);
    expect(
      (first.services.playback.current, first.services.toasts.value),
      (null, 'Телевизором теперь управляют с другого устройства'),
    );
    expect(first.player.toggles, 0);
    expect((tv.services.playback.current?.id, tv.player.opened.length, tv.player.stops), ('a', opened, 0));
  });

  test('нажатие в плеере второго меняет ролик, запоздалая просьба первого не проходит', () async {
    await second.services.playback.open(video('z'));
    await give(second);
    await second.services.playback.retry();
    expect(tv.services.playback.current?.id, 'z');
    final toggles = tv.player.toggles;
    await first.services.playback.player.seek(const Duration(seconds: 5));
    expect((tv.player.seeks.length, tv.player.toggles, tv.services.playback.current?.id), (0, toggles, 'z'));
    expect((first.services.tv.isOn, second.services.tv.isOn), (false, true));
  });

  test('пульт возвращается туда и обратно', () async {
    for (final (now, last) in [(second, first), (first, second), (second, first)]) {
      await give(now, picksUp: true);
      await until(() => !last.services.tv.isOn);
      expect((now.services.tv.isOn, tv.services.playback.current?.id), (true, 'a'));
    }
  });

  test('после выгрузки телевизор узнаёт своего, а чужому пульт сам не отдаёт', () async {
    Future<Object?> whose(Room phone) async =>
        ((await tv.services.tvHost.obey({'do': 'look', 'hand': phone.services.tv.hand}))! as Map)['whose'];
    expect((await whose(first), await whose(second)), ('mine', 'other'));
    await give(first);
    await Future<void>.delayed(Duration.zero);
    expect((await whose(first), await whose(second)), ('none', 'none'));
    expect(tv.services.playback.current, isNull);
  });
}
