import 'dart:async';

import 'package:flutter/foundation.dart';

import '../app/services.dart';
import '../cinema/web_film.dart';
import '../core/json.dart';
import '../feed/video.dart';
import '../journal/journal.dart';
import '../tv/tv_link.dart';
import 'web_memory.dart';
import 'web_mirror.dart';
import 'web_pane.dart';

/// Видео со страницы — на телевизор: само, когда его раскрыли на весь экран, или по кнопке.
class WebCast extends ChangeNotifier {
  WebCast(this._services, this._pane, this._memory) {
    _pane.onFilm = _heard;
  }

  static const _log = AppLog('Web');
  static const _noAddress = 'Сайт прячет это видео, телевизору его не отдать';

  /// Столько ждём вложенный плеер: сама страница видит только его рамку.
  static const _patience = Duration(milliseconds: 500);

  final Services _services;
  final WebPane _pane;
  final WebMemory _memory;
  late final mirror = WebMirror(_services, _pane);
  WebFind? _seen;
  Timer? _waiting;
  bool _isSending = false;

  /// Пока отправляли одно видео, человек открыл другое: уйдёт последнее.
  ({WebFind find, String mark})? _next;

  /// На странице что-то играет, и телевизор рядом.
  bool get canSend => _seen != null && (_services.tv.isOn || _services.hasTv);

  /// Открылась другая страница: прежнее видео осталось там.
  void leave() {
    _waiting?.cancel();
    if (_seen == null) return;
    _seen = null;
    notifyListeners();
  }

  void _heard(Object? said) {
    final about = Json(said),
        what = about['what'].string,
        find = WebFind.read(about),
        mark = about['mark'].string ?? '';
    if (mirror.hear(what, mark, find?.at ?? Duration.zero)) return;
    if (find != null && find.canSend) {
      final isNews = _seen == null;
      _seen = find;
      if (isNews) notifyListeners();
    }
    final isFull = what == 'full';
    if (!isFull && !(what == 'told' && _waiting != null)) return;
    if (isFull && (!_memory.fullOnTv || !_services.tv.isOn && !_services.hasTv)) return;
    if (find == null) return _wait();
    _waiting?.cancel();
    _waiting = null;
    unawaited(_send(find, mark));
  }

  void _wait() {
    _waiting?.cancel();
    _waiting = Timer(_patience, () {
      _waiting = null;
      final find = _seen;
      find == null ? _services.toasts.show(_noAddress) : unawaited(_send(find, ''));
    });
  }

  /// Кнопка: спрашиваем страницу, на каком месте видео сейчас.
  void press() {
    _wait();
    _pane.ask();
  }

  Future<void> _send(WebFind find, String mark) async {
    _next = (find: find, mark: mark);
    if (_isSending) return;
    _isSending = true;
    try {
      while (_next != null) {
        final next = _next!;
        _next = null;
        await _show(next.find, next.mark);
      }
    } finally {
      _isSending = false;
    }
  }

  void _refuse(String why) {
    _pane.pass('free:{"at":-2}');
    // Прежнее видео на телевизоре уже ни к чему: человек смотрит другое.
    if (mirror.isOn) {
      mirror.release();
      unawaited(_services.playback.close());
    }
    _services.toasts.show(why);
  }

  Future<void> _show(WebFind find, String mark) async {
    final film = find.film, own = find.youTube;
    if (own == null && find.isLocked) {
      return _refuse('Это видео под защитой от копирования: играть его может только сам сайт');
    }
    if (own == null && film == null) return _refuse(_noAddress);
    // Ролик YouTube телевизор ведёт сам, своей очередью: страница уходит в сторону. Видео сайта идёт вровень с ней.
    final isTwin = own == null && mark.isNotEmpty;
    if (!isTwin) _pane.calm();
    if (!_services.tv.isOn) await _services.tv.connect(_services.tellTv, showsOwn: true);
    final video = own == null
        ? await _services.cinema.takeWeb(find)
        : Video(id: own, title: find.title.replaceFirst(RegExp(r' - YouTube$'), ''));
    _log.notice('[web] на телевизор: ${own != null ? 'YouTube' : film!.kind.name}, с ${find.at.inSeconds} с');
    if (isTwin) mirror.hold(mark, video.id, find.at);
    _services.playback.places.keep(video.id, film?.isLive ?? false ? Duration.zero : find.at);
    _services.toasts.show('Отправляю на телевизор');
    await _services.playback.watch(video);
  }

  @override
  void dispose() {
    _waiting?.cancel();
    mirror.dispose();
    _pane.onFilm = null;
    super.dispose();
  }
}
