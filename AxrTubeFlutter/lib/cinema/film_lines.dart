import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../journal/journal.dart';
import 'film_bytes.dart';

/// Открытые линии к телевизору. Роутер может не пускать его к компьютеру, поэтому звонит компьютер, а телевизор
/// по свободной линии называет место в фильме и получает байты с него. Занятую линию сразу сменяет новая.
class FilmLines {
  FilmLines(this._host, this._port, this._key, this._film);

  static const _count = 4, _longest = 200;
  static const _pause = Duration(seconds: 1), _patience = Duration(seconds: 5);
  static const _log = AppLog('Films');

  final String _host, _key;
  final int _port;
  final FilmBytes _film;
  final _open = <Socket>{};
  bool _isClosed = false;

  void start() {
    for (var line = 0; line < _count; line++) {
      unawaited(_keep());
    }
  }

  void close() {
    _isClosed = true;
    for (final socket in [..._open]) {
      socket.destroy();
    }
  }

  Future<void> _keep() async {
    while (!_isClosed) {
      try {
        final socket = await Socket.connect(_host, _port, timeout: _patience);
        _open.add(socket);
        socket.done.ignore();
        try {
          if (!_isClosed) await _serve(socket);
        } finally {
          _open.remove(socket);
          socket.destroy();
        }
      } on Exception catch (error) {
        if (_isClosed) return;
        _log.notice('[film] линия оборвалась: $error');
        await Future<void>.delayed(_pause);
      }
    }
  }

  Future<void> _serve(Socket socket) async {
    final asked = Completer<int?>(), gone = Completer<void>(), line = BytesBuilder();
    void end() {
      if (!gone.isCompleted) gone.complete();
      if (!asked.isCompleted) asked.complete(null);
    }

    socket.listen(
      (bytes) {
        if (asked.isCompleted) return;
        line.add(bytes);
        if (bytes.contains(10) || line.length > _longest) asked.complete(_place(line.toBytes()));
      },
      onDone: end,
      onError: (_) => end(),
      cancelOnError: true,
    );
    socket
      ..setOption(SocketOption.tcpNoDelay, true)
      ..write('AXR1 $_key 0\n');
    final place = await asked.future;
    // Телевизор закрыл линию, ничего не спросив: откроем другую чуть погодя, а не в тот же миг.
    if (place == null) return Future<void>.delayed(_pause);
    final size = ByteData(8)..setInt64(0, await _film.length());
    socket.add(size.buffer.asUint8List());
    final parts = StreamIterator(_film.from(place));
    try {
      // Кусок торрента может не прийти ещё долго, а телевизор уже перемотал: ждём того, что случится раньше.
      while (await Future.any([parts.moveNext(), gone.future.then((_) => false)])) {
        socket.add(parts.current);
        await Future.any([socket.flush(), gone.future]);
        if (gone.isCompleted) return;
      }
      if (!gone.isCompleted) await socket.flush();
    } finally {
      parts.cancel().ignore();
    }
  }

  int? _place(List<int> bytes) {
    final words = ascii.decode(bytes, allowInvalid: true).trimRight().split(' ');
    return words.length == 3 && words[0] == 'AXR1' && words[1] == _key ? int.tryParse(words[2]) : null;
  }
}
