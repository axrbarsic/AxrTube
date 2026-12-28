import 'dart:async';

import 'package:flutter/material.dart';

import '../settings/settings.dart';

/// Вкладки нижней панели.
enum AppTab {
  home('Главная', Icons.home_outlined, Icons.home),
  shorts('Shorts', Icons.subscriptions_outlined, Icons.subscriptions),
  subscriptions('Подписки', Icons.video_library_outlined, Icons.video_library),
  films('Фильмы', Icons.movie_outlined, Icons.movie),
  downloads('Скачанное', Icons.arrow_circle_down_outlined, Icons.arrow_circle_down),
  you('Вы', Icons.account_circle_outlined, Icons.account_circle);

  const AppTab(this.title, this.icon, this.chosenIcon);
  final String title;
  final IconData icon, chosenIcon;

  /// Разделы Mac: только смотреть.
  static const desk = [home, subscriptions, films, you];

  /// «Фильмы» на телефоне открываются со вкладки «Вы». «Скачанное» есть только в боевом режиме: в обычном нижняя панель как в YouTube.
  static List<AppTab> visible(Settings settings) => [
    for (final tab in values)
      if (tab != films && (tab != shorts || settings.showShorts) && (tab != downloads || settings.combatMode)) tab,
  ];
}

/// Что открыто: вкладка и страницы над ней. У каждой вкладки своя стопка страниц.
class Pages extends ChangeNotifier {
  final navigators = {for (final tab in AppTab.values) tab: GlobalKey<NavigatorState>()};

  /// Сколько раз нажали на уже открытую вкладку: лента уходит вверх или обновляется.
  final reselected = {for (final tab in AppTab.values) tab: ValueNotifier(0)};
  AppTab tab = AppTab.home;

  NavigatorState? get _current => navigators[tab]!.currentState;

  void select(AppTab wanted) {
    if (wanted == tab) {
      if (_current?.canPop() ?? false) {
        _current!.popUntil((page) => page.isFirst);
      } else {
        reselected[tab]!.value++;
      }
      return;
    }
    tab = wanted;
    notifyListeners();
  }

  /// Страница ложится поверх открытой вкладки, панель с вкладками остаётся.
  void open(Widget screen) =>
      unawaited(_current?.push(MaterialPageRoute<void>(builder: (_) => screen)) ?? Future.value());

  /// Системная кнопка «назад». Страница может распорядиться ею сама. `false` — закрывать нечего.
  bool back() {
    if (!(_current?.canPop() ?? false)) return false;
    unawaited(_current!.maybePop());
    return true;
  }
}
