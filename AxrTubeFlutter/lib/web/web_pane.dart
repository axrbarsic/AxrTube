import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/json.dart';
import '../journal/journal.dart';
import 'film_watcher.dart';
import 'page_guard.dart';
import 'web_view.dart';

/// Окно со страницей: что в нём сейчас и чего от него можно попросить.
class WebPane extends ChangeNotifier {
  static const _common = MethodChannel('axrtube/web');
  static const _log = AppLog('Web');

  /// Сайт дал раздачу: ссылка magnet или содержимое файла .torrent.
  void Function(Object torrent)? onTorrent;

  /// Страница рассказала о видео.
  void Function(Object? said)? onFilm;

  /// Сказать человеку.
  void Function(String text)? onNote;

  String url = '', title = '';
  int progress = 100;
  bool canBack = false, canForward = false, isLoading = false;

  /// Почему страница не открылась.
  String? trouble;

  /// Видео раскрыто на весь экран (Android).
  bool isFull = false;

  /// Окно построено; новый номер означает новое окно.
  int? turn;
  String style = 'site';
  bool _resumes = false, _isAlive = true;
  MethodChannel? _channel;

  /// Что решено о рекламе; окно узнаёт об этом сразу.
  Map<String, Object?> Function() shield = () => const {'on': true, 'open': <String>[]};

  Map<String, Object?> get about => {
    'url': url,
    'style': style,
    'resumes': _resumes,
    'watcher': filmWatcher,
    'guard': pageGuard,
    'shield': shield(),
  };

  /// Само окно системы.
  Widget window() => WebView(key: ValueKey(turn), pane: this);

  void born(int id) {
    _channel?.setMethodCallHandler(null);
    _channel = MethodChannel('axrtube/web/$id')..setMethodCallHandler(_heard);
    // iPhone открывает страницу, не дожидаясь экрана, и первые новости придерживает.
    if (defaultTargetPlatform == TargetPlatform.iOS) _tell('hear');
  }

  /// Открыть адрес. [resumes] — вернуться туда, где остановились, вместе с путём назад.
  void go(String address, {bool resumes = false}) {
    url = address;
    title = '';
    trouble = null;
    isLoading = true;
    progress = 0;
    if (turn == null || resumes) {
      _resumes = resumes;
      turn = (turn ?? 0) + 1;
    } else {
      _tell('go', address);
    }
    notifyListeners();
  }

  void back() => _tell('back');
  void forward() => _tell('forward');
  void reload() => trouble == null ? _tell('reload') : go(url);
  void shrink() => _tell('shrink');
  void stop() => _tell('stop');

  /// Защиту от рекламы переключили: страница открывается заново.
  void reshield() => _tell('shield', shield());

  /// Пусть страница скажет, что играет и на каком месте.
  void ask() => _tell('ask');

  /// Рассказать странице о телевизоре: её видео повторяет за ним.
  void pass(String word) => _tell('pass', jsonEncode('axr-$word'));

  /// Видео ушло на телевизор: здесь оно замолкает и выходит из полного экрана.
  void calm() => _tell('calm');
  void rest({required bool isNeeded}) => _tell('rest', isNeeded);

  /// Другой вид сайтов: окно строится заново на том же месте.
  Future<void> restyle(String wanted) async {
    if (style == wanted) return;
    style = wanted;
    if (turn == null) return;
    await _ask('keep');
    if (_isAlive) go(url, resumes: true);
  }

  /// Забыть входы на все сайты.
  static Future<void> forgetSignIns() => _common.invokeMethod<void>('forget');

  void _tell(String what, [Object? about]) => unawaited(_ask(what, about));

  Future<void> _ask(String what, [Object? about]) async {
    try {
      await _channel?.invokeMethod<void>(what, about);
    } on Exception catch (error) {
      _log.error('окно не ответило на $what: $error');
    }
  }

  Future<void> _heard(MethodCall call) async {
    if (!_isAlive) return;
    final about = Json(call.arguments);
    switch (call.method) {
      case 'page':
        url = about['url'].string ?? url;
        title = about['title'].string ?? title;
        canBack = about['back'].isTrue;
        canForward = about['forward'].isTrue;
      case 'title':
        title = about.string ?? title;
      case 'started':
        isLoading = true;
        trouble = null;
      case 'progress':
        progress = about.integer ?? 100;
      case 'finished':
        isLoading = false;
      case 'trouble':
        trouble = about.string;
        isLoading = false;
        // Адрес сайта в журнал не пишем: куда ходит человек, его дело.
        _log.notice('страница не открылась: $trouble');
      case 'gone':
        _log.error('странице не хватило памяти, открываю заново');
        _resumes = false;
        turn = turn! + 1;
      case 'torrent':
        return onTorrent?.call(call.arguments as Object);
      case 'film':
        return onFilm?.call(call.arguments);
      case 'full':
        isFull = about.isTrue;
      case 'fetching':
        return onNote?.call('Беру файл раздачи…');
      case 'popup':
        return onNote?.call('Сайт хотел открыть чужое окно, не пустил');
      case 'note':
        return onNote?.call(about.string ?? '');
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _isAlive = false;
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }
}
