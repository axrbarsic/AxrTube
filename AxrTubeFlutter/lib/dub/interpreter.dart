import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'dub_link.dart';
import 'interpreter_files.dart';
import 'voice_pack.dart';

/// Переводчик TinyTranslate (Apache-2.0) на самом телефоне: YouTube переводить часто отказывается.
/// Общая часть скачивается один раз, каждый новый язык добавляет около 10 МБ.
class Interpreter extends ChangeNotifier {
  Interpreter(
    this._folder,
    this._client,
    this._link, {
    this._common = interpreterCommon,
    this._pause = const Duration(seconds: 3),
    this._languages = interpreterLanguages,
  });

  static final _home = Uri.parse(
    'https://raw.githubusercontent.com/dkaraush/tinytranslate/7a5531ca12c0712394664dd7dc9f94d888c9a6c5/models/',
  );

  /// Как YouTube называет языки иначе.
  static const _others = {'iw': 'he', 'in': 'id', 'fil': 'tl', 'nb': 'no', 'nn': 'no', 'ji': 'yi', 'jw': 'jv'};

  final Directory _folder;
  final http.Client _client;
  final DubLink _link;
  final List<(String, int, String)> _common;
  final Map<String, (int, String, int, String)> _languages;

  /// Приложение свернули или моргнул Wi-Fi: докачка продолжается сама.
  static const _attempts = 6;
  final Duration _pause;
  Future<void> _queue = Future.value();

  /// Какая часть скачана; `null` — сейчас не качаем.
  double? part;

  /// Имя языка у переводчика; `null` — такого языка он не знает.
  String? known(String language) {
    final plain = language.split(RegExp('[-_.]')).first.toLowerCase(), name = _others[plain] ?? plain;
    return _languages.containsKey(name) ? name : null;
  }

  VoicePack _pack(String language) {
    final (words, wordsHash, reader, readerHash) = _languages[language]!;
    return VoicePack(
      _folder,
      _client,
      _link.blob,
      home: _home,
      files: [..._common, ('$language.ttpack.gz', words, wordsHash), ('${language}_in.ttpack.gz', reader, readerHash)],
    );
  }

  bool isReady(String language) => _pack(language).isReady;

  /// Сколько осталось скачать для этого языка, байты.
  int missing(String language) => _pack(language).missing;

  /// Докачивает язык. Языки идут по очереди: общие файлы у них одни.
  Future<bool> prepare(String language) {
    final done = Completer<bool>();
    _queue = _queue.then((_) async {
      final pack = _pack(language);
      void tell() {
        part = pack.part;
        notifyListeners();
      }

      pack.addListener(tell);
      for (var attempt = 1; !pack.isReady && attempt <= _attempts; attempt++) {
        if (attempt > 1) await Future<void>.delayed(_pause);
        await pack.fetch();
      }
      pack
        ..removeListener(tell)
        ..dispose();
      part = null;
      notifyListeners();
      done.complete(pack.isReady);
    });
    return done.future;
  }

  Future<List<String>?> translate(String language, List<String> texts) =>
      _link.translate(_folder.path, language, texts);

  Future<void> rest() => _link.rest();

  void delete() {
    if (_folder.existsSync()) _folder.deleteSync(recursive: true);
    notifyListeners();
  }
}
