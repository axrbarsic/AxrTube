import 'package:flutter/foundation.dart';

import '../core/json.dart';
import '../core/saved_map.dart';
import 'web_address.dart';

typedef WebMark = ({String url, String title});

/// Что браузер помнит сам: закладки, последняя страница и вид сайтов. Входы на сайты хранит система.
class WebMemory extends ChangeNotifier {
  WebMemory(this._memory);

  static const _marks = 'web.marks', _last = 'web.last', _own = 'web.asSite', _full = 'web.fullOnPhone';

  /// Для начала: архив, где фильмы лежат свободно и у каждого есть торрент.
  static const _first = [(url: 'https://archive.org/details/feature_films', title: 'Internet Archive: фильмы')];

  final SavedMap _memory;

  List<WebMark> get marks => _memory[_marks] == null
      ? _first
      : [
          for (final one in Json(_memory[_marks]).list)
            if (one['url'].string case final url?) (url: url, title: one['title'].string ?? WebAddress.site(url)),
        ];

  bool isMarked(String url) => marks.any((one) => one.url == url);

  void mark(String url, String title) {
    if (!isMarked(url)) _keep([...marks, (url: url, title: title.isEmpty ? WebAddress.site(url) : title)]);
  }

  void unmark(String url) => _keep([
    for (final one in marks)
      if (one.url != url) one,
  ]);

  void _keep(List<WebMark> marks) {
    _memory[_marks] = [
      for (final one in marks) {'url': one.url, 'title': one.title},
    ];
    notifyListeners();
  }

  WebMark? get last {
    final last = Json(_memory[_last]), url = last['url'].string;
    return url == null ? null : (url: url, title: last['title'].string ?? WebAddress.site(url));
  }

  set last(WebMark? value) {
    if (value == last) return;
    _memory[_last] = value == null ? null : {'url': value.url, 'title': value.title};
    notifyListeners();
  }

  /// Видео, раскрытое на весь экран, сразу уходит на телевизор, если тот рядом.
  bool get fullOnTv => _memory[_full] != true;
  set fullOnTv(bool value) {
    _memory[_full] = value ? null : true;
    notifyListeners();
  }

  /// Сайты выглядят как задумано, а не в цветах AxrTube.
  bool get asSite => _memory[_own] == true;
  set asSite(bool value) {
    _memory[_own] = value;
    notifyListeners();
  }
}
