import '../app/services.dart';
import 'parcels.dart';
import 'parcels_screen.dart';

extension StartParcels on Services {
  /// Передача файлов: пока iPhone и Mac.
  void startParcels() {
    parcels = Parcels(
      toasts,
      () => profile.key,
      open: () {
        if (isPlayerOpen) {
          toasts.show('Сверните плеер: ждёт передача файлов', time: const Duration(seconds: 2));
          return false;
        }
        if (pages.navigators[pages.tab]!.currentState == null) return false;
        pages.open(const ParcelsScreen());
        return true;
      },
    )..start(profile);
  }
}
