import 'dart:async';
import 'dart:io';

import '../crowd/troupe.dart';
import '../journal/journal.dart';
import 'remark.dart';
import 'talk_link.dart';
import 'talk_packs.dart';

/// Читает перевод вслух по очереди, каждому человеку своим голосом. Пока читает, телефон себя не слушает.
class TalkVoice {
  TalkVoice(this._link, this._packs, this._favourite, {required this.onChange});

  /// Эхо комнаты затихает не сразу.
  static const _echo = Duration(milliseconds: 250);

  /// Отстали на столько сказанного — старое пропускаем.
  static const _most = 4;

  final TalkLink _link;
  final TalkPacks _packs;

  /// Голос, выбранный человеком.
  final int Function() _favourite;
  final void Function() onChange;
  late Troupe _troupe = Troupe(_favourite());
  final _queue = <(Remark, Map<int, int>)>[];
  int _turn = 0;
  bool _isBusy = false;

  /// Что звучит сейчас.
  Remark? now;

  /// Перевод в наушниках: слушать можно не прерываясь.
  bool isApart = false;

  /// Новый разговор — новые люди.
  void begin() => _troupe = Troupe(_favourite());

  void say(Remark remark, Map<int, int> heights) {
    _queue.add((remark, heights));
    if (_queue.length > _most) _queue.removeAt(0);
    if (!_isBusy) unawaited(_work());
  }

  Future<void> _work() async {
    final mine = ++_turn;
    _isBusy = true;
    if (!isApart) await _link.mute(isMuted: true);
    try {
      while (_queue.isNotEmpty && mine == _turn) {
        final (remark, heights) = _queue.removeAt(0);
        now = remark;
        onChange();
        for (final part in [...remark.parts]) {
          if (mine != _turn) break;
          final text = remark.isNative ? part.text : part.translated ?? '', who = part.who ?? 0;
          if (text.isEmpty) continue;
          final isSaid = await _utter(text, remark.target, _troupe.voiceOf(who, heights[who]));
          if (!isSaid) break;
        }
      }
    } on Exception catch (error) {
      const AppLog('Talk').error('голос не читает: $error');
    }
    if (mine != _turn) return;
    _isBusy = false;
    now = null;
    onChange();
    await Future<void>.delayed(_echo);
    if (!_isBusy) await _link.mute(isMuted: false);
  }

  Future<bool> _utter(String text, String language, int speaker) async {
    final mine = _turn;
    final ready = language == 'ru' ? (await _packs.stress.set([text])).texts.single : text;
    // Пока расставляли ударения, могли попросить замолчать.
    if (mine != _turn) return false;
    return _link.say(ready, language: language, folder: _packs.voice.path, speaker: speaker);
  }

  /// Проба: как звучит этот голос.
  Future<bool> sample(String text, int speaker) {
    hush();
    return _utter(text, 'ru', speaker);
  }

  /// Замолкает и освобождает память голоса.
  void rest() {
    hush();
    unawaited(_link.rest());
  }

  /// Просто текст, вне разговора.
  Future<void> read(String text, String language) async {
    hush();
    final mine = _turn;
    for (final piece in text.split('\n')) {
      if (mine != _turn) return;
      if (piece.trim().isNotEmpty && !await _utter(piece, language, _favourite())) return;
    }
  }

  Future<bool> play(File record) {
    hush();
    return _link.play(record.path);
  }

  void hush() {
    _turn++;
    _queue.clear();
    final wasBusy = _isBusy;
    _isBusy = false;
    now = null;
    unawaited(_link.hush());
    if (wasBusy) unawaited(_link.mute(isMuted: false));
  }
}
