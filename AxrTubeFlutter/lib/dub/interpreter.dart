import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'dub_link.dart';
import 'interpreter_files.dart';
import 'pack_queue.dart';
import 'voice_pack.dart';

/// Переводчик TinyTranslate (Apache-2.0) на самом телефоне: YouTube переводить часто отказывается.
/// Общая часть скачивается один раз, каждый новый язык добавляет около 10 МБ.
class Interpreter extends PackQueue {
  Interpreter(
    this._folder,
    this._client,
    this._link, {
    this._common = interpreterCommon,
    Duration pause = const Duration(seconds: 3),
    this._languages = interpreterLanguages,
    this._writers = interpreterWriters,
  }) : super(pause);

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
  final Map<String, (int, String)> _writers;

  /// Имя языка у переводчика; `null` — такого языка он не знает.
  String? known(String language) {
    final plain = language.split(RegExp('[-_.]')).first.toLowerCase(), name = _others[plain] ?? plain;
    return _languages.containsKey(name) ? name : null;
  }

  VoicePack _pack(String language, String target) {
    final (words, wordsHash, reader, readerHash) = _languages[language]!;
    final (ownWords, ownHash, _, _) = _languages[target]!;
    final (writer, writerHash) = _writers[target]!;
    return VoicePack(
      _folder,
      _client,
      _link.blob,
      home: _home,
      files: [
        ..._common,
        ('$target.ttpack.gz', ownWords, ownHash),
        ('${target}_out.ttpack.gz', writer, writerHash),
        ('$language.ttpack.gz', words, wordsHash),
        ('${language}_in.ttpack.gz', reader, readerHash),
      ],
    );
  }

  bool isReady(String language, [String target = 'ru']) => _pack(language, target).isReady;

  /// Сколько осталось скачать для этого языка, байты.
  int missing(String language, [String target = 'ru']) => _pack(language, target).missing;

  /// Сколько скачать для нескольких пар сразу: общие файлы считаем один раз.
  int missingAll(Iterable<(String, String)> pairs) =>
      VoicePack.missingIn([for (final (language, target) in pairs) _pack(language, target)]);

  /// Докачивает язык. Языки идут по очереди: общие файлы у них одни.
  Future<bool> prepare(String language, [String target = 'ru']) => bring(() => _pack(language, target));

  Future<List<String>?> translate(String language, List<String> texts, {String target = 'ru'}) =>
      _link.translate(_folder.path, language, target, texts);

  Future<void> rest() => _link.rest();

  int get weight => VoicePack.weigh(_folder);

  /// Скачанные языки.
  List<String> get languages => [
    for (final name in _languages.keys)
      if (File('${_folder.path}/$name.ttpack').existsSync()) name,
  ];

  void delete() {
    if (_folder.existsSync()) _folder.deleteSync(recursive: true);
    notifyListeners();
  }
}
