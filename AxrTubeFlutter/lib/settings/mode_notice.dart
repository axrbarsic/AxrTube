import '../look/toast.dart';
import 'settings.dart';

/// Режим переключают из шапки, плеера и настроек, а сообщение о нём одно.
void announceMode(Settings settings, Toasts toasts) {
  var wasCombat = settings.combatMode;
  settings.addListener(() {
    if (wasCombat == settings.combatMode) return;
    wasCombat = settings.combatMode;
    toasts.show(wasCombat ? 'Боевой режим: только звук' : 'Боевой режим выключен');
  });
}
