import 'saved_sound.dart';
import 'silence.dart';
import 'sound_download.dart';

/// Другие телефоны того же человека в той же домашней сети.
abstract interface class Helpers {
  /// Что они знают о запрете YouTube.
  Iterable<Silence> get silences;

  /// Сколько телефонов, считая этот, спрашивают YouTube.
  int get sharers;

  /// Чей телефон рядом: «iPhone»; `null` — никого.
  String? get names;

  /// Ролик у соседа уже готов: YouTube о нём можно не спрашивать.
  bool has(String videoId, {required bool withFilm});

  /// Ролик нужен обоим, и скачать его выпало соседу.
  bool takes(String videoId);

  /// Копия готового ролика; `null` — не вышло или отменили. Не отдавший ролик сосед о нём больше не вспоминается.
  Future<SavedSound?> borrow(DownloadOrder order);
}

class NoHelpers implements Helpers {
  const NoHelpers();

  @override
  Iterable<Silence> get silences => const [];
  @override
  int get sharers => 1;
  @override
  String? get names => null;
  @override
  bool has(String videoId, {required bool withFilm}) => false;
  @override
  bool takes(String videoId) => false;
  @override
  Future<SavedSound?> borrow(DownloadOrder order) async => null;
}
