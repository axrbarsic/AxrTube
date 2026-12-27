import '../downloads/saved_sound.dart';
import '../feed/video.dart';
import '../journal/journal.dart';
import '../youtube/source_resolver.dart';
import 'kept_streams.dart';

typedef Resolve =
    Future<PlayableSource> Function(String videoId, {bool audioOnly, bool lightest, Set<String> excluded});

/// Откуда играть ролик: с телефона, из кэша просмотра или из сети.
class SourceFinder {
  const SourceFinder(this._resolve, this._saved, this._streams);

  static const _quick = Duration(seconds: 4);

  final Resolve _resolve;
  final SavedSound? Function(String videoId) _saved;
  final KeptStreams? _streams;

  /// Скачанный звук играет без сети, а при обрыве заменяет и видео. Недавно смотренное есть в кэше.
  /// [forReceiver]: телевизору файл с телефона не отдать, ему нужен поток.
  /// [excluded] задают, когда ролик уже оборвался: значит, в кэше дальше пусто.
  Future<PlayableSource> find(
    Video video, {
    required bool isSoundOnly,
    required bool lightest,
    Set<String>? excluded,
    bool forReceiver = false,
  }) async {
    final saved = _saved(video.id), sound = saved?.filmSource ?? saved?.source, isRepair = excluded != null;
    if (saved != null && isSoundOnly) return saved.source;
    if (saved?.filmSource case final film? when !forReceiver) return film;
    try {
      final asked = _resolve(video.id, audioOnly: isSoundOnly, lightest: lightest, excluded: excluded ?? const {})
        ..ignore();
      // Ролик лежит на телефоне целиком: если YouTube не ответил быстро, играем с диска.
      final whole = isRepair || forReceiver ? null : await _streams?.whole(video.id, audioOnly: isSoundOnly);
      final found = whole == null ? await asked : await asked.timeout(_quick, onTimeout: () => whole);
      _streams?.note(found, audioOnly: isSoundOnly);
      return found;
    } on Exception catch (error) {
      const AppLog('Player').error('${video.id}: источник не дали: $error');
      final kept = sound ?? (isRepair ? null : await _streams?.restore(video.id, audioOnly: isSoundOnly));
      if (kept != null) return kept;
      rethrow;
    }
  }
}
