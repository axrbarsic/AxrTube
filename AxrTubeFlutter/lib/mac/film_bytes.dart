import 'dart:convert';
import 'dart:io';

/// Фильм как череда байт с любого места.
abstract interface class FilmBytes {
  Future<int> length();
  Stream<List<int>> from(int place);
}

/// Готовый файл на диске.
class DiskFilm implements FilmBytes {
  const DiskFilm(this._file);

  final File _file;

  @override
  Future<int> length() => _file.length();
  @override
  Stream<List<int>> from(int place) => _file.openRead(place);
}

/// Файл, который торрент ещё качает: движок сам торопит те куски, что спросили, и отдаёт их, как только получит.
class TorrentFilm implements FilmBytes {
  TorrentFilm(Uri link, this._size)
    : _link = link.replace(userInfo: ''),
      _pass = 'Basic ${base64Encode(utf8.encode(link.userInfo))}';

  final Uri _link;
  final int _size;
  final String _pass;

  @override
  Future<int> length() async => _size;

  @override
  Stream<List<int>> from(int place) async* {
    if (place >= _size) return;
    final client = HttpClient();
    try {
      final request = await client.getUrl(_link);
      request.headers
        ..set(HttpHeaders.authorizationHeader, _pass)
        ..set(HttpHeaders.rangeHeader, 'bytes=$place-');
      final answer = await request.close();
      if (answer.statusCode != HttpStatus.partialContent && !(place == 0 && answer.statusCode == HttpStatus.ok)) {
        throw HttpException('торрент ответил ${answer.statusCode}');
      }
      yield* answer;
    } finally {
      client.close(force: true);
    }
  }
}
