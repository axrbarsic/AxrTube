import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Чего хотят с клавиатуры. Клавиши те же, что на сайте YouTube.
enum MacWish { play, back, forward, next, full, leave, search }

abstract final class MacKeys {
  static const step = Duration(seconds: 10);

  /// `null` — клавиша не наша или человек сейчас печатает.
  static MacWish? read(KeyEvent event) {
    if (event is KeyUpEvent) return null;
    final key = event.logicalKey, isAgain = event is KeyRepeatEvent, keyboard = HardwareKeyboard.instance;
    if (keyboard.isMetaPressed) return key == LogicalKeyboardKey.keyF && !isAgain ? MacWish.search : null;
    if (keyboard.isControlPressed || keyboard.isAltPressed) return null;
    if (key == LogicalKeyboardKey.escape) return isAgain ? null : MacWish.leave;
    if (_isTyping) return null;
    // Буквы — по месту на клавиатуре: в русской раскладке они те же.
    final wish = switch (event.physicalKey) {
      PhysicalKeyboardKey.arrowLeft || PhysicalKeyboardKey.keyJ => MacWish.back,
      PhysicalKeyboardKey.arrowRight || PhysicalKeyboardKey.keyL => MacWish.forward,
      PhysicalKeyboardKey.space || PhysicalKeyboardKey.keyK => MacWish.play,
      PhysicalKeyboardKey.keyN => MacWish.next,
      PhysicalKeyboardKey.keyF => MacWish.full,
      PhysicalKeyboardKey.slash => MacWish.search,
      _ => null,
    };
    return isAgain && wish != MacWish.back && wish != MacWish.forward ? null : wish;
  }

  static bool get _isTyping => switch (FocusManager.instance.primaryFocus?.context) {
    final place? => place.widget is EditableText || place.findAncestorWidgetOfExactType<EditableText>() != null,
    _ => false,
  };
}
