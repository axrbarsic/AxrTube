import '../settings/settings.dart';
import 'player.dart';

extension TrackChoice on Player {
  /// Качество и язык звука из настроек.
  Future<void> applyChoice(Settings settings) async {
    await setQuality(settings.quality);
    await setSound(settings.soundLanguage ?? Settings.ownLanguage);
  }
}
