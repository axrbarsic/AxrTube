import 'dart:async';

import 'package:flutter/material.dart';

import '../settings/settings.dart';

/// Вкладки нижней панели.
enum AppTab {
  home('Главная', Icons.home_outlined, Icons.home),
  shorts('Shorts', Icons.video_library_outlined, Icons.video_library),
  subscriptions('Подписки', Icons.subscriptions_outlined, Icons.subscriptions),
  downloads('Скачанное', Icons.arrow_circle_down_outlined, Icons.arrow_circle_down),
  you('Вы', Icons.account_circle_outlined, Icons.account_circle);

  const AppTab(this.title, this.icon, this.chosenIcon);
  final String title;
  final IconData icon, chosenIcon;

  /// «Скачанное» есть только в боевом режиме: в обычном нижняя панель как в YouTube.
  static List<AppTab> visible(Settings settings) => [
    for (final tab in values)
      if ((tab != shorts || settings.showShorts) && (tab != downloads || settings.combatMode)) tab,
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

  /// Системная кнопка «назад». `false` — закрывать нечего.
  bool back() {
    if (!(_current?.canPop() ?? false)) return false;
    _current!.pop();
    return true;
  }
}
