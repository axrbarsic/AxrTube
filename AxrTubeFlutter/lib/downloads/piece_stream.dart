import 'dart:async';
import 'dart:collection';
import 'dart:math';

/// Отдаёт куски строго по порядку, а качает их несколькими руками без остановок. Куски звука крошечные:
/// скорость упирается в ожидание ответа, поэтому один медленный ответ не должен держать остальные.
class PieceStream<T> {
  PieceStream(this._links, this._fetch, {required this.hands});

  /// Во сколько раз готовых и начатых кусков может быть больше, чем рук.
  static const _ahead = 3;

  final List<Uri> _links;
  final Future<T> Function(Uri link) _fetch;

  /// Сколько запросов держать сразу. Меняется на ходу: соседние ролики заканчиваются.
  final int Function() hands;

  final _begun = Queue<Completer<T>>();
  int _next = 0, _working = 0;
  bool _isStopped = false;

  bool get isEmpty => _begun.isEmpty && _next >= _links.length;

  /// Следующий по порядку кусок.
  Future<T> take() {
    _fill();
    final first = _begun.removeFirst();
    return first.future.whenComplete(_fill);
  }

  /// Новых запросов больше не будет, начатые доработают впустую.
  void stop() => _isStopped = true;

  void _fill() {
    final wanted = max(1, hands());
    while (!_isStopped && _working < wanted && _next < _links.length && _begun.length < wanted * _ahead) {
      final place = Completer<T>();
      // Об отказе узнают, когда дойдёт очередь; до неё это не «потерянная» ошибка.
      place.future.ignore();
      _begun.add(place);
      unawaited(_load(_links[_next++], place));
    }
  }

  Future<void> _load(Uri link, Completer<T> place) async {
    _working++;
    try {
      place.complete(await _fetch(link));
    } on Object catch (error, trace) {
      place.completeError(error, trace);
      // После отказа начатое дальше не пригодится: адреса возьмут заново.
      _isStopped = true;
    }
    _working--;
    _fill();
  }
}
