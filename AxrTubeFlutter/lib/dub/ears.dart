import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../feed/video.dart';
import '../transcript/web_vtt.dart';
import 'ear_files.dart';
import 'heard.dart';
import 'pack_queue.dart';
import 'voice_pack.dart';

/// Распознавание речи на самом телефоне.
abstract interface class EarLink {
  /// На каком языке говорят в файле; `null` — речи не слышно.
  Future<String?> language(String path, String folder);

  /// Слушает файл и рассказывает по ходу дела; `false` — не вышло или остановили.
  Future<bool> hear(String id, String path, String folder, String model, String language);
  Future<void> stop();
  set onHeard(void Function(String id, String words) listener);
}

class SystemEars implements EarLink {
  static const _channel = MethodChannel('axrtube/ears');

  @override
  Future<String?> language(String path, String folder) =>
      _channel.invokeMethod('language', {'path': path, 'folder': folder});

  @override
  Future<bool> hear(String id, String path, String folder, String model, String language) async =>
      await _channel.invokeMethod<bool>('hear', {
        'id': id,
        'path': path,
        'folder': folder,
        'model': model,
        'language': language,
      }) ??
      false;

  @override
  Future<void> stop() => _channel.invokeMethod('stop');

  @override
  set onHeard(void Function(String id, String words) listener) => _channel.setMethodCallHandler((call) async {
    if (call.arguments case {'id': final String id, 'words': final String words}) listener(id, words);
  });
}

/// Достаёт звук ролика файлом; `null` — передумали.
typedef TakeSound =
    Future<File?> Function(
      Video video, {
      required bool Function() isCancelled,
      required void Function(double part) onPart,
    });

/// Слух: у ролика нет субтитров, и телефон сам разбирает, что в нём говорят. TinyASR (Apache-2.0),
/// одна модель на несколько языков, около 35 МБ.
class Ears extends PackQueue {
  Ears(
    this._folder,
    this._client,
    this._link,
    this._blob,
    this._take, {
    this._common = earCommon,
    this._models = earModels,
    Duration pause = const Duration(seconds: 3),
  }) : super(pause) {
    _link.onHeard = (id, words) {
      if (id == _id) _tell?.call(Heard.read(words));
    };
  }

  static final _home = Uri.parse(
    'https://raw.githubusercontent.com/dkaraush/tinyasr/c2e03f26442ab2e4b9e14c3919a85eede2f86d84/models/',
  );

  final Directory _folder;
  final http.Client _client;
  final EarLink _link;
  final Future<String?> Function(String path) _blob;
  final TakeSound _take;
  final List<(String, int, String)> _common;
  final Map<String, (int, String)> _models;
  String? _id;
  void Function(List<Cue> cues)? _tell;

  /// Какая часть звука ролика уже на телефоне; `null` — не качаем.
  double? taken;

  /// Модель, которая понимает этот язык; `null` — такой нет.
  String? modelOf(String language) {
    final plain = language.split('-').first;
    return _models.keys.where((name) => name.split('-').contains(plain)).firstOrNull;
  }

  /// Без языка — только то, что нужно, чтобы его узнать.
  VoicePack _pack(String? language) {
    final model = language == null ? null : modelOf(language);
    return VoicePack(
      _folder,
      _client,
      _blob,
      home: _home,
      files: [..._common, if (model != null) ('$model.tzf.gz', _models[model]!.$1, _models[model]!.$2)],
    );
  }

  bool isReady([String? language]) => _pack(language).isReady;

  /// Сколько осталось скачать, байты.
  int missing([String? language]) => _pack(language).missing;
  int missingAll(Iterable<String> languages) =>
      VoicePack.missingIn([for (final language in languages) _pack(language)]);
  String get path => _folder.path;
  Future<bool> prepare([String? language]) => bring(() => _pack(language));

  Future<File?> take(Video video, {required bool Function() isCancelled}) async {
    var percent = -1;
    try {
      return await _take(
        video,
        isCancelled: isCancelled,
        onPart: (part) {
          final now = (part * 100).floor();
          if (now == percent || isCancelled()) return;
          percent = now;
          taken = part;
          notifyListeners();
        },
      );
    } finally {
      if (!isCancelled()) {
        taken = null;
        notifyListeners();
      }
    }
  }

  Future<String?> language(File sound) => _link.language(sound.path, _folder.path);

  /// Разбирает речь, отдавая реплики по мере готовности. `false` — не вышло или остановили.
  Future<bool> hear(String id, File sound, String language, void Function(List<Cue> cues) tell) {
    _id = id;
    _tell = tell;
    return _link.hear(id, sound.path, _folder.path, modelOf(language)!, language);
  }

  void stop() {
    _id = null;
    _tell = null;
    taken = null;
    unawaited(_link.stop());
  }

  int get weight => VoicePack.weigh(_folder);

  /// Языки скачанных моделей.
  List<String> get languages => {
    for (final name in _models.keys)
      if (File('$path/$name.tzf').existsSync()) ...name.split('-'),
  }.toList();

  void delete() {
    if (_folder.existsSync()) _folder.deleteSync(recursive: true);
    notifyListeners();
  }
}
