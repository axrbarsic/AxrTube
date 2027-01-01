import 'package:flutter/foundation.dart';

import '../core/saved_map.dart';

/// Три занятия переводчика.
enum TalkMode {
  live('Эфир'),
  pair('Диалог'),
  text('Текст');

  const TalkMode(this.title);
  final String title;
}

/// Как человек настроил переводчик.
class TalkOptions extends ChangeNotifier {
  TalkOptions(this._memory);

  /// Вместо языка: узнавать самому.
  static const auto = 'auto';

  final SavedMap _memory;

  void _set(String key, Object value) {
    if (_memory[key] == value) return;
    _memory[key] = value;
    notifyListeners();
  }

  String _word(String key, String usual) => _memory[key] as String? ?? usual;
  bool _flag(String key, {required bool usual}) => _memory[key] as bool? ?? usual;

  TalkMode get mode => TalkMode.values.asNameMap()[_memory['mode']] ?? TalkMode.live;
  set mode(TalkMode mode) => _set('mode', mode.name);

  /// Эфир и текст: с какого языка на какой.
  String get from => _word('from', auto);
  set from(String value) => _set('from', value);
  String get to => _word('to', 'ru');
  set to(String value) => _set('to', value);

  /// Диалог: язык хозяина телефона и собеседника.
  String get mine => _word('mine', 'ru');
  set mine(String value) => _set('mine', value);
  String get other => _word('other', 'en');
  set other(String value) => _set('other', value);

  /// Читать перевод вслух. В диалоге без этого собеседник не поймёт, а в эфире голос перебивал бы говорящего.
  bool get isAloud => _flag(mode == TalkMode.pair ? 'aloudPair' : 'aloudLive', usual: mode == TalkMode.pair);
  set isAloud(bool value) => _set(mode == TalkMode.pair ? 'aloudPair' : 'aloudLive', value);

  /// Перевод звучит в наушниках, и микрофон его не слышит.
  bool get hasHeadphones => _flag('headphones', usual: false);
  set hasHeadphones(bool value) => _set('headphones', value);

  /// Различать людей и дать каждому свой голос. Переключатель один с роликами: `Settings.manyVoices`.
  bool get knowsPeople => _flag('people', usual: true);
  set knowsPeople(bool value) => _set('people', value);

  /// Говорят тихо или далеко.
  bool get isQuiet => _flag('quiet', usual: false);
  set isQuiet(bool value) => _set('quiet', value);
  bool get withoutNoise => _flag('clean', usual: true);
  set withoutNoise(bool value) => _set('clean', value);

  /// Хранить вместе с переводом и живой голос.
  bool get keepsSound => _flag('sound', usual: false);
  set keepsSound(bool value) => _set('sound', value);
}
