import '../journal/journal.dart';

/// Кто сменил ролик. Без этого по журналу не понять, почему он переключился «сам».
abstract final class TurnReason {
  static const hand = 'выбран на экране', outside = 'кнопка наушников или экрана блокировки';
  static const ended = 'прежний кончился', again = 'заново';
  static const tv = 'так переключил телевизор', remote = 'кнопка пульта';

  static void note(String id, String kind, String why, {required bool isSoundOnly}) =>
      const AppLog('Player').notice('[open] $id: ${isSoundOnly ? 'нужен звук' : 'нужно видео'}, $kind, $why');
}
