import 'package:flutter/material.dart';

import '../app/pages.dart';
import '../app/services.dart';
import '../downloads/overview.dart';
import '../look/glass.dart';
import '../look/look.dart';
import '../look/press.dart';
import '../look/touch.dart';
import '../player/mini_player.dart';
import '../player/resume_card.dart';

/// Нижняя панель на стекле: свёрнутый ролик, полоса закачки и вкладки.
class BottomTabs extends StatelessWidget {
  const BottomTabs({required this.tabs, required this.hasVideo, required this.hasLine, this.offers = false, super.key});

  static const height = 50.5;

  final List<AppTab> tabs;
  final bool hasVideo, hasLine;

  /// Предложить вернуться к последнему, что смотрели.
  final bool offers;

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context), look = Look.of(context), isShorts = services.pages.tab == AppTab.shorts;
    final content = Column(
      children: [
        if (hasVideo) const MiniPlayer() else if (offers) const ResumeCard(),
        ColoredBox(
          color: look.divider,
          child: const SizedBox(height: 0.5, width: double.infinity),
        ),
        if (hasLine) DownloadLine(library: services.library),
        SizedBox(
          height: height - 0.5,
          child: Row(
            children: [
              for (final tab in tabs)
                Expanded(
                  child: _Button(tab: tab, isLight: isShorts),
                ),
            ],
          ),
        ),
      ],
    );
    return isShorts ? ColoredBox(color: Colors.black, child: content) : Glass(child: content);
  }
}

class _Button extends StatelessWidget {
  const _Button({required this.tab, required this.isLight});

  final AppTab tab;

  /// Над чёрной лентой Shorts надписи белые в любой теме.
  final bool isLight;

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context), look = Look.of(context), isOn = services.pages.tab == tab;
    final color = isLight ? Colors.white : look.primary;
    final showsCount = tab == (services.settings.combatMode ? AppTab.downloads : AppTab.you);
    return Semantics(
      selected: isOn,
      child: Press(
        squeezes: false,
        touch: Touch.choice,
        onTap: () => services.pages.select(tab),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 3,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(isOn ? tab.chosenIcon : tab.icon, size: 26.4, color: color),
                if (tab == AppTab.subscriptions) Positioned(right: -5, top: -1, child: _NewsDot(services: services)),
                if (showsCount) Positioned(left: 14, top: -5, child: DownloadCount(library: services.library)),
              ],
            ),
            Text(
              tab.title,
              maxLines: 1,
              style: TextStyle(fontSize: 10, fontWeight: isOn ? FontWeight.w500 : FontWeight.normal, color: color),
            ),
          ],
        ),
      ),
    );
  }
}

/// В подписках есть ролики, которых человек ещё не видел.
class _NewsDot extends StatelessWidget {
  const _NewsDot({required this.services});

  final Services services;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: services.news,
    builder: (context, _) => services.news.hasUnvisited
        ? Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(color: Look.of(context).accent, shape: BoxShape.circle),
          )
        : const SizedBox.shrink(),
  );
}
