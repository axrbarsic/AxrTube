import '../feed/wording.dart';

/// Ждёт устройство, ждёт разрешения, идёт, дошла, застряла.
enum ParcelStage { waiting, asking, moving, done, stuck }

typedef Peer = ({String id, String name});

/// Посылка: файлы и папки, которые идут на другое своё устройство или оттуда.
class Parcel {
  const Parcel({
    required this.id,
    required this.title,
    required this.peer,
    required this.stage,
    this.isMine = true,
    this.files = 0,
    this.size = 0,
    this.done = 0,
    this.problem,
    this.path,
  });

  factory Parcel.read(Map<Object?, Object?> map) => Parcel(
    id: map['id'] as String? ?? '',
    title: map['title'] as String? ?? '',
    peer: map['peer'] as String? ?? '',
    stage: ParcelStage.values.asNameMap()[map['stage']] ?? ParcelStage.waiting,
    isMine: map['mine'] == true,
    files: map['files'] as int? ?? 0,
    size: map['size'] as int? ?? 0,
    done: map['done'] as int? ?? 0,
    problem: map['problem'] as String?,
    path: map['path'] as String?,
  );

  final String id, title, peer;
  final bool isMine;
  final int files, size, done;
  final ParcelStage stage;
  final String? problem;

  /// Где лежит принятый файл, если он один и приложение может открыть его само.
  final String? path;

  double get part => size == 0 ? (stage == ParcelStage.done ? 1 : 0) : (done / size).clamp(0, 1).toDouble();

  String get _amount => [
    if (files > 1) '$files ${Wording.plural(files, 'файл', 'файла', 'файлов')}',
    if (size > 0) Wording.bytes(size),
  ].join(', ');

  /// Одна строка под названием. [speed] — байт в секунду.
  String words(int speed) {
    final amount = _amount, tail = amount.isEmpty ? '' : ' · $amount';
    return switch (stage) {
      ParcelStage.done => '${isMine ? 'Отправлено на $peer' : 'Получено с $peer'}$tail',
      ParcelStage.stuck => problem ?? 'Не получилось',
      ParcelStage.asking => 'Подтвердите на $peer, это нужно один раз',
      // О простом обрыве понятнее говорят строки ниже.
      ParcelStage.waiting when problem != null && problem != 'Связь прервалась' => problem!,
      ParcelStage.waiting when done > 0 => 'Прервано на ${(part * 100).floor()} %, продолжу, когда $peer будет рядом',
      ParcelStage.waiting => 'Жду $peer: откройте на нём AxrTube',
      ParcelStage.moving => [
        '${Wording.bytes(done)} из ${Wording.bytes(size)}',
        if (speed > 0) '${Wording.bytes(speed)}/с',
        if (speed > 0) 'осталось ${Wording.clock(Duration(seconds: (size - done) ~/ speed))}',
      ].join(' · '),
    };
  }
}
