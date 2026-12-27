import '../player/player.dart';
import '../youtube/source_resolver.dart';

/// У компьютера своего плеера нет: он только пульт и источник фильма.
class QuietPlayer implements Player {
  const QuietPlayer();

  @override
  Stream<PlayerState> get states => const Stream.empty();
  @override
  Stream<List<double>> get scope => const Stream.empty();
  @override
  Stream<bool> get turns => const Stream.empty();
  @override
  Future<void> open(PlayableSource source, {Duration start = Duration.zero, bool hasCover = true}) async {}
  @override
  Future<void> toggle() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> seek(Duration position) async {}
  @override
  Future<void> setSpeed(double speed) async {}
  @override
  Future<void> setQuality(int? height) async {}
  @override
  Future<void> setSound(String? language) async {}
  @override
  Future<void> retryReceiver() async {}
  @override
  Future<bool> chooseReceiver() async => false;
}
