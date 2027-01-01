import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../dub/pack_queue.dart';
import '../dub/voice_pack.dart';
import '../journal/journal.dart';
import 'room.dart';

/// Различает людей по голосу на самом телефоне.
abstract interface class CrowdLink {
  /// Подходит ли телефон.
  Future<bool> isHere();

  /// Слушает файл и рассказывает по ходу дела; `false` — не вышло или остановили.
  Future<bool> hear(String id, String path, String model);
  Future<void> stop();
  set onNews(void Function(String id, String lines, Duration place) listener);
}

class SystemCrowd implements CrowdLink {
  static const _channel = MethodChannel('axrtube/crowd');

  @override
  Future<bool> isHere() async => await _channel.invokeMethod<bool>('isHere') ?? false;
  @override
  Future<bool> hear(String id, String path, String model) async =>
      await _channel.invokeMethod<bool>('hear', {'id': id, 'path': path, 'model': model}) ?? false;
  @override
  Future<void> stop() => _channel.invokeMethod('stop');
  @override
  set onNews(void Function(String id, String lines, Duration place) listener) =>
      _channel.setMethodCallHandler((call) async {
        if (call.arguments case {'id': final String id, 'lines': final String lines, 'place': final int place}) {
          listener(id, lines, Duration(milliseconds: place));
        }
      });
}

/// Кто говорит: NVIDIA Nemotron 3 Diarization (OpenMDW-1.1), до восьми человек. Качается один раз, 107 МБ.
class Crowd extends PackQueue {
  Crowd(this._folder, this._client, this._link, this._hash, {this._files = files, Duration? pause})
    : super(pause ?? const Duration(seconds: 3)) {
    _link.onNews = (id, lines, place) {
      if (id == _id) _tell?.call(lines, place);
    };
  }

  static final _home = Uri.parse(
    'https://huggingface.co/nvidia/Nemotron-3-Diarization/resolve/52a432672732425e4c19765b9fec9b5810e6f4ba/',
  );
  static const files = [
    ('Nemotron-3-Diarization.q8_0.gguf', 107012128, '08456d9e22cd9a323c0364d98375f3746d6e68507ebb705cd46438c534c7a3a1'),
  ];

  final Directory _folder;
  final http.Client _client;
  final CrowdLink _link;
  final Future<String?> Function(String path) _hash;
  final List<(String, int, String)> _files;
  String? _id;
  void Function(String lines, Duration place)? _tell;

  /// Телефон подходит. До ответа системы считаем, что нет.
  bool isHere = false;

  Future<void> look() async {
    try {
      isHere = await _link.isHere();
    } on Exception catch (error) {
      const AppLog('Crowd').error('не узнал о телефоне: $error');
    }
    if (isHere) notifyListeners();
  }

  VoicePack get _pack => VoicePack(_folder, _client, _hash, home: _home, files: _files);
  bool get isReady => _pack.isReady;
  int get missing => _pack.missing;
  int get weight => _pack.weight;
  String get model => '${_folder.path}/${_files.first.$1}';
  Future<bool> prepare() => bring(() => _pack);

  /// Пока этот телефон ни разу не справился, на время работы кладём метку. Осталась после запуска — прошлый раз
  /// приложение закрылось прямо на этом месте, и без просьбы человека мы сюда не возвращаемся.
  File get _mark => File('${_folder.path}/trying');
  File get _proof => File('${_folder.path}/proven');
  bool _isTrying = false;
  bool get isBroken => !_isTrying && _mark.existsSync();

  /// Можно ли звать прямо сейчас.
  bool get isFit => isHere && isReady && !isBroken;

  void begin() {
    _isTrying = true;
    if (!_proof.existsSync()) _mark.createSync(recursive: true);
  }

  /// Первый ответ получен: телефон справляется.
  void prove() {
    if (!_proof.existsSync()) _proof.createSync(recursive: true);
    if (_mark.existsSync()) _mark.deleteSync();
  }

  void end() {
    _isTrying = false;
    if (_mark.existsSync()) _mark.deleteSync();
  }

  /// Человек просит попробовать ещё раз.
  void forgive() {
    end();
    notifyListeners();
  }

  /// Последний ролик, прослушанный целиком: сменили голос — второй раз не слушаем.
  (String, Room)? _last;

  /// Кто говорил в этом ролике, если его недавно слушали целиком.
  Room? roomOf(String id) => _last?.$1 == id ? _last!.$2 : null;

  /// Слушает звук ролика; [tell] — кто говорит и до какого места это уже точно. `false` — не вышло или остановили.
  Future<bool> hear(String id, File sound, void Function(Room room, Duration sure) tell) async {
    // Последние секунды ещё могут измениться: модель слушает их с запасом.
    const lag = Duration(seconds: 11), whole = Duration(days: 1);
    if (_last case (final known, final room) when known == id) {
      tell(room, whole);
      return true;
    }
    final room = Room();
    _tell = (lines, place) {
      prove();
      room.read(lines);
      tell(room, place - lag);
    };
    _id = id;
    begin();
    try {
      final isWhole = await _link.hear(id, sound.path, model);
      if (_id != id) return false;
      if (isWhole) {
        _last = (id, room);
        tell(room, whole);
      }
      return isWhole;
    } finally {
      if (_id == id) {
        _id = null;
        _tell = null;
      }
      end();
    }
  }

  void stop() {
    _id = null;
    _tell = null;
    // На iPhone этой части ещё нет, и останавливать там некого.
    if (isHere) unawaited(_link.stop());
  }

  void delete() {
    stop();
    if (_folder.existsSync()) _folder.deleteSync(recursive: true);
    notifyListeners();
  }
}
