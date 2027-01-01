import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../dub/pack_queue.dart';
import '../dub/voice_pack.dart';
import '../journal/journal.dart';

/// Различает людей по голосу на самом телефоне.
abstract interface class CrowdLink {
  /// Подходит ли телефон.
  Future<bool> isHere();
}

class SystemCrowd implements CrowdLink {
  static const _channel = MethodChannel('axrtube/crowd');

  @override
  Future<bool> isHere() async => await _channel.invokeMethod<bool>('isHere') ?? false;
}

/// Кто говорит: NVIDIA Nemotron 3 Diarization (OpenMDW-1.1), до восьми человек. Качается один раз, 107 МБ.
class Crowd extends PackQueue {
  Crowd(this._folder, this._client, this._link, this._hash, {this._files = files, Duration? pause})
    : super(pause ?? const Duration(seconds: 3));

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

  void delete() {
    if (_folder.existsSync()) _folder.deleteSync(recursive: true);
    notifyListeners();
  }
}
