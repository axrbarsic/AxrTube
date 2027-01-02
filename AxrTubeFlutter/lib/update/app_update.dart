import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../app/version.dart';
import '../core/json.dart';
import '../core/saved_map.dart';
import '../dub/voice_pack.dart';
import '../journal/journal.dart';

/// Вышедшая версия: что в ней нового, сколько весит и какой у файла отпечаток.
typedef Release = ({String version, int size, String sha256, List<String> notes});

enum UpdateStage { idle, checking, newest, found, loading, failed }

/// Обновление приложения на Android: узнаёт о новой версии на странице проекта, качает файл и отдаёт его системе.
/// Чужой файл Android поверх нашего не поставит: подпись должна совпасть.
class AppUpdate extends ChangeNotifier {
  AppUpdate(this._folder, this._client, this._hash, this._install, this._memory, {this.current = appVersion}) {
    _tidy();
  }

  static const home = 'https://github.com/axrbarsic/AxrTube/releases', file = 'AxrTube.apk';
  static const _log = AppLog('Update'), _often = Duration(hours: 6), _patience = Duration(seconds: 20);

  final Directory _folder;
  final http.Client _client;
  final Future<String?> Function(String path) _hash;
  final Future<void> Function(String path) _install;
  final SavedMap _memory;
  final String current;

  UpdateStage stage = UpdateStage.idle;
  Release? release;
  String? problem;
  VoicePack? _pack;
  DateTime? _checkedAt;

  /// Скачанная часть, от 0 до 1.
  double get part => _pack?.part ?? 0;
  bool get isBusy => stage == UpdateStage.checking || stage == UpdateStage.loading;

  /// Есть что ставить: об этом говорит карточка.
  bool get isWaiting => release != null;

  /// Спрашивает, вышла ли новая версия. Без [isAsked] — сама, не чаще раза в шесть часов, и о неудаче молчит.
  Future<void> check({bool isAsked = false}) async {
    final last = _checkedAt;
    if (isBusy || (!isAsked && last != null && DateTime.now().difference(last) < _often)) return;
    final before = stage;
    _to(isAsked ? UpdateStage.checking : stage);
    try {
      final answer = await _client.get(Uri.parse('$home/latest/download/latest.json')).timeout(_patience);
      if (answer.statusCode != 200) throw HttpException('ответ ${answer.statusCode}');
      final fresh = read(utf8.decode(answer.bodyBytes));
      _checkedAt = DateTime.now();
      // Пока спрашивали, человек мог уже нажать «Обновить».
      if (stage == UpdateStage.loading) return;
      release = isNewer(fresh.version, current) ? fresh : null;
      _log.notice('на странице ${fresh.version}, стоит $current');
      _to(release == null ? UpdateStage.newest : UpdateStage.found);
    } on Exception catch (error) {
      _log.notice('не узнал о новой версии: $error');
      if (stage == UpdateStage.loading) return;
      problem = 'Не удалось проверить. Нужен интернет';
      _to(isAsked ? UpdateStage.failed : before);
    }
  }

  /// Новая версия, о которой ещё не говорили; второй раз о ней не напомнит.
  Release? takeNews() {
    final fresh = release;
    if (fresh == null || _memory['updateTold'] == fresh.version) return null;
    _memory['updateTold'] = fresh.version;
    return fresh;
  }

  /// Качает, если ещё не скачано, и открывает системное окно установки.
  Future<void> update() async {
    final fresh = release;
    if (fresh == null || isBusy) return;
    final pack = _pack = VoicePack(
      Directory('${_folder.path}/${fresh.version}'),
      _client,
      _hash,
      files: [(file, fresh.size, fresh.sha256)],
      home: Uri.parse('$home/download/android-${fresh.version}/'),
    )..addListener(notifyListeners);
    _to(UpdateStage.loading);
    await pack.fetch();
    pack.removeListener(notifyListeners);
    problem = pack.problem;
    try {
      if (pack.isReady) await _install('${pack.path}/$file');
    } on Exception catch (error) {
      _log.error('установка не открылась: $error');
      problem = 'Установка не открылась. Попробуйте ещё раз';
    }
    _to(problem == null ? UpdateStage.found : UpdateStage.failed);
  }

  void _to(UpdateStage next) {
    if (next != UpdateStage.failed) problem = null;
    stage = next;
    notifyListeners();
  }

  /// Файлы уже поставленных версий больше не нужны.
  void _tidy() {
    if (!_folder.existsSync()) return;
    for (final old in _folder.listSync().whereType<Directory>()) {
      if (!isNewer(old.uri.pathSegments.lastWhere((one) => one.isNotEmpty), current)) old.deleteSync(recursive: true);
    }
  }

  static final _shape = RegExp(r'^\d+\.\d+\.\d+$');

  /// Разбирает latest.json. Номер версии попадает в адрес и путь, поэтому годятся только цифры.
  static Release read(String text) {
    final about = Json(jsonDecode(text)),
        version = about['version'].string ?? '',
        sha256 = about['sha256'].string ?? '';
    final size = about['size'].integer ?? 0;
    if (!_shape.hasMatch(version) || sha256.length != 64 || size <= 0) throw const FormatException('описание версии');
    return (
      version: version,
      size: size,
      sha256: sha256,
      notes: [for (final note in about['notes'].list) ?note.string],
    );
  }

  static bool isNewer(String one, String other) {
    if (!_shape.hasMatch(one) || !_shape.hasMatch(other)) return false;
    final left = one.split('.').map(int.parse).toList(), right = other.split('.').map(int.parse).toList();
    for (var index = 0; index < 3; index++) {
      if (left[index] != right[index]) return left[index] > right[index];
    }
    return false;
  }
}
