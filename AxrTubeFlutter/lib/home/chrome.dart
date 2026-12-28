import 'package:flutter/material.dart';

import '../app/services.dart';
import '../look/glass.dart';
import '../look/look.dart';
import '../look/press.dart';
import '../player/receiver_button.dart';
import '../settings/settings_screen.dart';
import '../tv/tv_button.dart';
import 'search_screen.dart';

/// Вкладка с верхней панелью на стекле: лента уходит под неё.
class TabPage extends StatelessWidget {
  const TabPage({required this.builder, this.extra, this.extraHeight = 0, this.showsSettings = false, super.key});

  /// Отступы содержимого: сверху панель, снизу вкладки и свёрнутый ролик.
  final Widget Function(BuildContext context, EdgeInsets insets) builder;

  /// Строка под панелью на том же стекле.
  final Widget? extra;
  final double extraHeight;
  final bool showsSettings;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Material(
      color: Look.of(context).background,
      child: Stack(
        children: [
          Positioned.fill(
            child: builder(
              context,
              EdgeInsets.only(top: top + TopBar.height + extraHeight, bottom: TabBarHeight.of(context)),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: Glass(
              child: Padding(
                padding: EdgeInsets.only(top: top),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TopBar(showsSettings: showsSettings),
                    ?extra,
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Логотип, боевой режим, поиск, а на вкладке «Вы» ещё и настройки.
class TopBar extends StatelessWidget {
  const TopBar({this.showsSettings = false, super.key});

  static const height = 48.0;

  final bool showsSettings;

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context), settings = services.settings, look = Look.of(context);
    if (services.isDesk) return const _DeskBar();
    return SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.only(left: 14, right: 4),
        child: Row(
          spacing: 2,
          children: [
            const Logo(),
            const Spacer(),
            ListenableBuilder(
              listenable: settings,
              builder: (_, _) => IconPress(
                settings.combatMode ? Icons.offline_bolt : Icons.offline_bolt_outlined,
                label: 'Боевой режим',
                size: 26.4,
                color: settings.combatMode ? look.accent : look.primary,
                onTap: () => settings.combatMode = !settings.combatMode,
              ),
            ),
            const ReceiverIcon(),
            TvButton(color: look.primary, picksUp: true),
            IconPress(
              Icons.search,
              label: 'Поиск',
              size: 24,
              color: look.primary,
              onTap: () => services.pages.open(const SearchScreen()),
            ),
            if (showsSettings)
              IconPress(
                Icons.settings_outlined,
                label: 'Настройки',
                size: 24,
                color: look.primary,
                onTap: () => services.pages.open(const SettingsScreen()),
              ),
          ],
        ),
      ),
    );
  }
}

/// На Mac логотип и разделы сбоку, а сверху остаются поиск и телевизор.
class _DeskBar extends StatelessWidget {
  const _DeskBar();

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context), look = Look.of(context);
    return SizedBox(
      height: TopBar.height,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          spacing: 12,
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Press(
                    label: 'Поиск',
                    squeezes: false,
                    onTap: () => services.pages.open(const SearchScreen()),
                    child: Container(
                      height: 32,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(8)),
                      child: Row(
                        spacing: 8,
                        children: [
                          Icon(Icons.search, size: 18, color: look.secondary),
                          Expanded(
                            child: Text('Поиск', style: TextStyle(fontSize: 14, color: look.secondary)),
                          ),
                          Text('⌘F', style: TextStyle(fontSize: 12, color: look.secondary)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            TvButton(color: look.primary, picksUp: true),
          ],
        ),
      ),
    );
  }
}

/// Красный значок и название, нарисованные самим приложением.
class Logo extends StatelessWidget {
  const Logo({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'AxrTube',
    excludeSemantics: true,
    child: Row(
      spacing: 4,
      children: [
        Container(
          width: 30,
          height: 21,
          decoration: BoxDecoration(color: Look.brandRed, borderRadius: BorderRadius.circular(6)),
          child: const Icon(Icons.play_arrow_rounded, size: 17, color: Colors.white),
        ),
        Text(
          'AxrTube',
          style: TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.bold,
            letterSpacing: -1,
            color: Look.of(context).primary,
          ),
        ),
      ],
    ),
  );
}

/// Страница поверх вкладки: заголовок по центру и содержимое, которое проходит под вкладками.
class SubPage extends StatelessWidget {
  const SubPage({required this.title, required this.builder, this.actions = const [], super.key});

  final String title;
  final List<Widget> actions;
  final Widget Function(BuildContext context, EdgeInsets insets) builder;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      toolbarHeight: 48,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_ios_new, size: 21),
        tooltip: 'Назад',
        onPressed: () => Navigator.of(context).pop(),
      ),
      title: Text(title),
      actions: actions,
    ),
    body: builder(context, EdgeInsets.only(bottom: TabBarHeight.of(context))),
  );
}
