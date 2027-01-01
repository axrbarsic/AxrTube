import 'dart:async';

import 'package:flutter/foundation.dart';

import '../crowd/crowd.dart';
import '../dub/ears.dart';
import '../dub/interpreter.dart';
import '../dub/voice_pack.dart';
import '../stress/stress.dart';

/// Одна нейросеть в общем списке.
enum SpeechPart { voice, stress, interpreter, ears, crowd, sight }

/// Все нейросети речи в одном месте: что скачано, сколько весит, докачать и удалить. Ими пользуются ролики,
/// «Переводчик» и «Текст в видео».
class SpeechPacks extends ChangeNotifier {
  SpeechPacks(this.voice, {this.interpreter, this.ears, this.stress, this.crowd, this.sight}) {
    for (final source in _sources) {
      source.addListener(notifyListeners);
    }
  }

  final VoicePack voice;
  final Interpreter? interpreter;
  final Ears? ears;
  final Stress? stress;
  final Crowd? crowd;

  /// Глубина для «Матрицы» через камеру: к речи не относится, но все нейросети живут в одном списке.
  final VoicePack? sight;
  late final List<Listenable> _sources = [voice, ?interpreter, ?ears, ?stress, ?crowd, ?sight];

  /// Какие есть на этом устройстве.
  List<SpeechPart> get parts => [
    SpeechPart.voice,
    if (stress != null) SpeechPart.stress,
    if (interpreter != null) SpeechPart.interpreter,
    if (ears != null) SpeechPart.ears,
    if (crowd?.isHere ?? false) SpeechPart.crowd,
    if (sight != null) SpeechPart.sight,
  ];

  /// Сколько скачать, байты. Из языков заранее нужен английский, остальные приходят по ходу дела.
  int missingOf(SpeechPart part) => switch (part) {
    SpeechPart.voice => voice.missing,
    SpeechPart.stress => stress?.missing ?? 0,
    SpeechPart.interpreter => interpreter?.missing('en') ?? 0,
    SpeechPart.ears => ears?.missing('en') ?? 0,
    SpeechPart.crowd => crowd?.missing ?? 0,
    SpeechPart.sight => sight?.missing ?? 0,
  };
  bool isReady(SpeechPart part) => missingOf(part) == 0;

  /// Какая часть скачана; `null` — сейчас не качаем.
  double? partOf(SpeechPart part) => switch (part) {
    SpeechPart.voice => voice.part,
    SpeechPart.stress => stress?.part,
    SpeechPart.interpreter => interpreter?.part,
    SpeechPart.ears => ears?.part,
    SpeechPart.crowd => crowd?.part,
    SpeechPart.sight => sight?.part,
  };

  /// Сколько места занимает, байты.
  int weightOf(SpeechPart part) => switch (part) {
    SpeechPart.voice => voice.weight,
    SpeechPart.stress => stress?.weight ?? 0,
    SpeechPart.interpreter => interpreter?.weight ?? 0,
    SpeechPart.ears => ears?.weight ?? 0,
    SpeechPart.crowd => crowd?.weight ?? 0,
    SpeechPart.sight => sight?.weight ?? 0,
  };

  /// Скачанные языки.
  List<String> languagesOf(SpeechPart part) => switch (part) {
    SpeechPart.interpreter => interpreter?.languages ?? const [],
    SpeechPart.ears => ears?.languages ?? const [],
    _ => const [],
  };

  int get weight => parts.fold(0, (sum, part) => sum + weightOf(part));

  /// Без чего ролики не заговорят по-русски. Различать людей и видеть глубину для этого не обязательно.
  int get basic => [
    for (final part in parts)
      if (part != SpeechPart.crowd && part != SpeechPart.sight) missingOf(part),
  ].fold(0, (sum, size) => sum + size);
  int get missing => parts.fold(0, (sum, part) => sum + missingOf(part));

  /// Что скачать не вышло.
  final _failed = <SpeechPart>{};
  bool isFailed(SpeechPart part) => _failed.contains(part) && !isReady(part);

  Future<bool> fetch(SpeechPart part) async {
    if (isReady(part)) return true;
    _failed.remove(part);
    final isDone = switch (part) {
      SpeechPart.voice => await _fetchPack(voice),
      SpeechPart.stress => await stress?.prepare(),
      SpeechPart.interpreter => await interpreter?.prepare('en'),
      SpeechPart.ears => await ears?.prepare('en'),
      SpeechPart.crowd => await crowd?.prepare(),
      SpeechPart.sight => sight == null ? null : await _fetchPack(sight!),
    };
    if (isDone ?? true) return true;
    _failed.add(part);
    notifyListeners();
    return false;
  }

  static Future<bool> _fetchPack(VoicePack pack) async {
    await pack.fetch();
    return pack.isReady;
  }

  /// Идёт ли закачка всего сразу.
  bool isFetchingAll = false;

  /// Скачивает всё по очереди. Что-то не вышло — остальное всё равно качаем.
  Future<void> fetchAll() async {
    if (isFetchingAll) return;
    isFetchingAll = true;
    notifyListeners();
    for (final part in parts) {
      if (!isFetchingAll) break;
      await fetch(part);
    }
    isFetchingAll = false;
    notifyListeners();
  }

  /// Останавливает закачку всего: начатый набор, кроме голоса, докачается. Скачанное остаётся.
  void stop() {
    isFetchingAll = false;
    voice.stop();
    sight?.stop();
    notifyListeners();
  }

  /// Голос, перевод с английского, распознавание английской речи и ударения.
  Future<void> fetchBasic() async {
    await fetch(SpeechPart.voice);
    if (voice.isReady) await prepare();
  }

  /// То же без голоса.
  Future<void> prepare() async {
    for (final part in const [SpeechPart.interpreter, SpeechPart.ears, SpeechPart.stress]) {
      await fetch(part);
    }
  }

  void delete(SpeechPart part) {
    _failed.remove(part);
    switch (part) {
      case SpeechPart.voice:
        voice.delete();
      case SpeechPart.stress:
        stress?.delete();
      case SpeechPart.interpreter:
        interpreter?.delete();
      case SpeechPart.ears:
        ears?.delete();
      case SpeechPart.crowd:
        crowd?.delete();
      case SpeechPart.sight:
        sight?.delete();
    }
  }

  void deleteAll() {
    isFetchingAll = false;
    parts.forEach(delete);
  }

  @override
  void dispose() {
    for (final source in _sources) {
      source.removeListener(notifyListeners);
    }
    super.dispose();
  }
}
