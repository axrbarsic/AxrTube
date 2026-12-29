import 'dart:async';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../look/look.dart';
import '../look/press.dart';
import '../look/touch.dart';
import '../tv/axr_mark.dart';
import '../tv/tv_link.dart';

/// Крупные плитки по две в ряд. Последняя без пары занимает весь ряд.
class AxrTiles extends StatelessWidget {
  const AxrTiles({required this.tiles, super.key});

  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Column(
      spacing: 10,
      children: [
        for (var first = 0; first < tiles.length; first += 2)
          Row(
            spacing: 10,
            children: [
              Expanded(child: tiles[first]),
              if (first + 1 < tiles.length) Expanded(child: tiles[first + 1]),
            ],
          ),
      ],
    ),
  );
}

class AxrTile extends StatelessWidget {
  const AxrTile({required this.icon, required this.title, required this.note, required this.onTap, super.key});

  final IconData icon;
  final String title, note;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Press(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(14)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 28, color: look.isMatrix ? look.accent : Look.brandRed),
            const SizedBox(height: 12),
            _Words(title: title, note: note),
          ],
        ),
      ),
    );
  }
}

/// Название и пояснение, каждое в одну строку: плитки в ряду всегда одной высоты.
class _Words extends StatelessWidget {
  const _Words({required this.title, required this.note});

  final String title, note;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 3,
      children: [
        // На узком экране длинное название чуть мельче, но целиком.
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            title,
            maxLines: 1,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: look.primary),
          ),
        ),
        Text(
          note,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13, color: look.secondary),
        ),
      ],
    );
  }
}

/// Телевизор с AxrTube: видно ли его и что с ним сейчас.
class TvTile extends StatelessWidget {
  const TvTile({required this.services, super.key});

  final Services services;

  void _tap() {
    if (services.tv.isOn || services.hasTv) return unawaited(services.turnTv(picksUp: true));
    services.toasts.show('Включите телевизор и откройте на нём AxrTube');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: services.tvSigns,
    builder: (context, _) {
      final look = Look.of(context), isOn = services.tv.isOn;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        child: Press(
          touch: Touch.act,
          onTap: _tap,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(14)),
            child: Row(
              spacing: 14,
              children: [
                AxrMark(color: look.isMatrix ? look.accent : look.primary, isOn: isOn, height: 32),
                Expanded(
                  child: _Words(
                    title: 'Телевизор',
                    note: isOn
                        ? 'Подключён. Нажмите, чтобы вернуть сюда'
                        : (services.hasTv ? 'Рядом. Нажмите, чтобы подключить' : 'Рядом не виден'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
