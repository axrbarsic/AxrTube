import 'package:flutter/material.dart';

import '../account/sign_in_screen.dart';
import '../app/pages.dart';
import '../app/services.dart';
import '../home/chrome.dart';
import '../look/look.dart';
import '../look/pictures.dart';
import '../look/press.dart';
import '../look/touch.dart';
import '../parcels/parcels_screen.dart';
import '../settings/settings_screen.dart';

/// Меню сбоку. Сверху место под кнопки окна.
class SideBar extends StatelessWidget {
  const SideBar({super.key});

  static const width = 212.0;

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context), look = Look.of(context), pages = services.pages;
    return Container(
      width: width,
      padding: const EdgeInsets.fromLTRB(10, 44, 10, 12),
      decoration: BoxDecoration(
        // Как у системных программ: панель чуть серее содержимого.
        color: look.isDark ? look.elevated : const Color(0xFFF3F2F4),
        border: Border(right: BorderSide(color: look.divider, width: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(padding: EdgeInsets.fromLTRB(10, 0, 0, 18), child: Logo()),
          for (final tab in AppTab.desk)
            _Item(
              icon: pages.tab == tab ? tab.chosenIcon : tab.icon,
              title: tab.title,
              isOn: pages.tab == tab,
              onTap: () => pages.select(tab),
            ),
          if (services.parcels != null)
            _Item(icon: Icons.swap_vert, title: 'Передача файлов', onTap: () => pages.open(const ParcelsScreen())),
          const Spacer(),
          _Item(icon: Icons.settings_outlined, title: 'Настройки', onTap: () => pages.open(const SettingsScreen())),
          ListenableBuilder(
            listenable: Listenable.merge([services.account, services.profile]),
            builder: (context, _) => services.account.isSignedIn
                ? _Item(
                    leading: Avatar(title: services.profile.name, size: 20, link: services.profile.picture),
                    title: services.profile.name,
                    onTap: () => pages.select(AppTab.you),
                  )
                : _Item(icon: Icons.login, title: 'Войти', onTap: () => openSignIn(context)),
          ),
        ],
      ),
    );
  }
}

class _Item extends StatefulWidget {
  const _Item({required this.title, required this.onTap, this.icon, this.leading, this.isOn = false});

  final String title;
  final IconData? icon;
  final Widget? leading;
  final bool isOn;
  final VoidCallback onTap;

  @override
  State<_Item> createState() => _ItemState();
}

class _ItemState extends State<_Item> {
  bool _isUnder = false;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return MouseRegion(
      onEnter: (_) => setState(() => _isUnder = true),
      onExit: (_) => setState(() => _isUnder = false),
      child: Press(
        squeezes: false,
        touch: Touch.choice,
        onTap: widget.onTap,
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: look.primary.withValues(alpha: widget.isOn ? 0.1 : (_isUnder ? 0.05 : 0)),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            spacing: 10,
            children: [
              SizedBox.square(
                dimension: 20,
                child:
                    widget.leading ?? Icon(widget.icon, size: 20, color: look.isMatrix ? look.accent : Look.brandRed),
              ),
              Expanded(
                child: Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: widget.isOn ? FontWeight.w600 : FontWeight.w400,
                    color: look.primary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
