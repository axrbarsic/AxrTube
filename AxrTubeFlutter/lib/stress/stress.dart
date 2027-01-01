import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:http/http.dart' as http;

import '../dub/pack_queue.dart';
import '../dub/voice_pack.dart';
import '../journal/journal.dart';
import 'stress_book.dart';
import 'stress_files.dart';
import 'stress_marks.dart';
import 'stress_mind.dart';

typedef _Order = ({List<String> texts, bool isCareful, SendPort answer});
typedef Stressed = ({List<String> texts, List<bool> areSure});

/// Ударения для русского голоса: скачиваются один раз, 21 МБ, и считаются в стороне от экрана.
class Stress extends PackQueue {
  Stress(this._folder, this._client, this._hash, {Uri? home, this._files = stressFiles, Duration? pause})
    : _home = home ?? stressHome,
      super(pause ?? const Duration(seconds: 3));

  /// Словарь занимает память, поэтому без дела уходит.
  static const _patience = Duration(seconds: 90);

  final Directory _folder;
  final http.Client _client;
  final Future<String?> Function(String path) _hash;
  final Uri _home;
  final List<(String, int, String)> _files;
  Future<SendPort>? _worker;
  Isolate? _isolate;
  Timer? _rest;
  int _busy = 0;

  VoicePack get _pack => VoicePack(_folder, _client, _hash, home: _home, files: _files);
  bool get isReady => _pack.isReady;
  int get missing => _pack.missing;
  int get weight => _pack.weight;
  Future<bool> prepare() => bring(() => _pack);

  /// Тексты с ударениями. Пока словарь не скачан, возвращает их как есть: голос прочтёт по-своему.
  Future<Stressed> set(List<String> texts, {bool isCareful = true}) async {
    if (texts.isEmpty || !isReady) return _untouched(texts);
    _rest?.cancel();
    _busy++;
    final answer = ReceivePort();
    try {
      (await (_worker ??= _start())).send((texts: texts, isCareful: isCareful, answer: answer.sendPort));
      return await answer.first.timeout(const Duration(seconds: 60)) as Stressed;
    } on Object catch (error) {
      const AppLog('Stress').error('не расставлены: $error');
      _stop();
      return _untouched(texts);
    } finally {
      answer.close();
      if (--_busy == 0) _rest = Timer(_patience, _stop);
    }
  }

  static Stressed _untouched(List<String> texts) => (texts: texts, areSure: [for (final _ in texts) true]);

  Future<SendPort> _start() async {
    final door = ReceivePort();
    _isolate = await Isolate.spawn(_work, (door.sendPort, _folder.path), onError: door.sendPort);
    final first = await door.first;
    if (first is SendPort) return first;
    throw FormatException('словарь не открылся: $first');
  }

  static Future<void> _work((SendPort, String) start) async {
    final (door, folder) = start;
    final marks = open(folder), orders = ReceivePort();
    door.send(orders.sendPort);
    await for (final _Order order in orders.cast<_Order>()) {
      final done = [for (final text in order.texts) marks.set(text, isCareful: order.isCareful)];
      order.answer.send((texts: [for (final one in done) one.$1], areSure: [for (final one in done) one.$2]));
    }
  }

  static StressMarks open(String folder) => StressMarks(
    StressBook(File('$folder/book.bin').readAsBytesSync()),
    StressMind(File('$folder/mind.bin').readAsBytesSync()),
    LineSplitter.split(File('$folder/forks.txt').readAsStringSync()),
  );

  void _stop() {
    _rest?.cancel();
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _worker = null;
  }

  void delete() {
    _stop();
    if (_folder.existsSync()) _folder.deleteSync(recursive: true);
    notifyListeners();
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }
}
